# Day 8: ReplicaSets 🔁

> You asked for 3 Pods. A ReplicaSet keeps **exactly 3**: if one crashes, it starts another; if there's an extra, it deletes one. Even at 2 AM, while you sleep. Today you learn how it counts, the surprise that catches everyone, and why you'll usually let a Deployment manage it for you.

⏱️ **Time:** about 90 minutes · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** beginner

🏠 [Course home](../README.md) · ⬅️ [Day 7: YAML Manifests](../module-07-yaml-manifests/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: a Pod alone can't heal](#1-the-problem-a-pod-alone-cant-heal)
2. [What is a ReplicaSet?](#2-what-is-a-replicaset)
3. [Anatomy of a ReplicaSet](#3-anatomy-of-a-replicaset)
4. [How it counts: labels, not names](#4-how-it-counts-labels-not-names)
5. [The reconcile loop](#5-the-reconcile-loop)
6. [Ownership: who does this Pod belong to?](#6-ownership-who-does-this-pod-belong-to)
7. [What a ReplicaSet does NOT do](#7-what-a-replicaset-does-not-do)
8. [ReplicaSet vs Deployment](#8-replicaset-vs-deployment)
9. [Hands-on labs](#9-hands-on-labs)
10. [Break and fix](#10-break-and-fix)
11. [Commands cheat sheet](#11-commands-cheat-sheet)
12. [Quiz and interview questions](#12-quiz-and-interview-questions)

---

## Files in This Folder

```
module-08-replicasets/
├── README.md                          ← you are here
├── manifests/
│   ├── 00-namespace.yaml              ← namespace "day8" for all labs
│   ├── 01-replicaset.yaml             ← your first ReplicaSet (3 nginx Pods)
│   ├── 02-orphan-pod.yaml             ← a manual Pod with app=web (the surprise)
│   ├── 03-safe-pod.yaml               ← the same Pod with a safe label
│   ├── 04-replicaset-set-based.yaml   ← matchExpressions selector
│   └── 05-deployment.yaml             ← sneak peek: Deployment → ReplicaSet → Pods
├── broken/                            ← 4 broken setups to debug (section 10)
│   ├── 01-selector-mismatch.yaml
│   ├── 02-missing-selector.yaml
│   ├── 03-bad-image.yaml
│   └── 04-quota-blocked.yaml
└── scripts/
    ├── watch-rs.sh                    ← live view: ReplicaSets, Pods, owners, events
    └── chaos.sh                       ← deletes random Pods so you can watch healing
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-08-replicasets`

---

## 1. The Problem: a Pod Alone Can't Heal

On Day 6 you created a Pod by hand. Now imagine it's your college fest website, running as **one Pod**:

```
9:00 PM   Results announced. 5,000 students open the site.
9:02 PM   The Pod runs out of memory and dies.
9:02 PM   Nobody restarts it. The site is down.
9:40 PM   You wake up to 200 WhatsApp messages. 😱
```

A bare Pod has **no one watching it**. If its node dies, or you delete it by mistake, it is gone for good.

> The kubelet does restart a crashed **container** inside a Pod. But if the **Pod itself** is deleted or its node disappears, nothing brings it back. That's the job of a controller.

What you actually want:

- "Always run **3** copies" (one dying doesn't take the site down)
- "If one disappears, **make a new one**, automatically"
- "If I say 5, make it 5"

That's exactly what a ReplicaSet does.

---

## 2. What Is a ReplicaSet?

A **ReplicaSet** is a Kubernetes object that keeps a **fixed number of identical Pods** running at all times.

### 🏏 Think of a cricket team

A team always has **11 players on the field**. A fielder gets injured? The **12th man** runs in. Nobody calls a meeting. The rule is simple: *count the players; if it isn't 11, fix it.*

| Cricket | Kubernetes |
|---|---|
| "Always 11 on the field" | `replicas: 3` |
| How the umpire knows who's in the team | **label selector** (`app: web`) |
| The 12th man, ready to come in | the Pod **template** |
| The captain watching the field | the **ReplicaSet controller** (inside kube-controller-manager) |

---

## 3. Anatomy of a ReplicaSet

Open [`manifests/01-replicaset.yaml`](manifests/01-replicaset.yaml):

```yaml
apiVersion: apps/v1
kind: ReplicaSet
metadata:
  name: web
  namespace: day8
spec:
  replicas: 3            # 1. HOW MANY: the desired count
  selector:              # 2. WHICH ONES: how it finds and counts its Pods
    matchLabels:
      app: web
  template:              # 3. RECIPE: what a new Pod looks like
    metadata:
      labels:
        app: web         #    must match the selector
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
```

Only three things matter:

| Field | Question it answers | Notes |
|---|---|---|
| `replicas` | **How many?** | Defaults to 1 if you leave it out |
| `selector` | **Which Pods count as mine?** | Required in `apps/v1`. Cannot be changed after creation |
| `template` | **What does a new Pod look like?** | A full Pod spec, minus `apiVersion`/`kind`. Its labels **must** match the selector |

> ⚠️ If the template's labels don't match the selector, the API server **rejects** the ReplicaSet. Otherwise it would create Pods it can't count, forever. You'll see this error in [Broken #1](#10-break-and-fix).

---

## 4. How It Counts: Labels, Not Names

This is the most important idea today.

A ReplicaSet does **not** keep a list of Pod names. Every time it checks, it asks:

> "How many Pods in my namespace match `app: web`?"

That has two big consequences.

### 😳 Surprise 1: it adopts Pods it didn't create

If a Pod with a matching label exists and **has no owner** (an "orphan"), the ReplicaSet **adopts** it and counts it.

```
ReplicaSet wants 3     +   your manual Pod with app: web
[🟩][🟩][🟩]                 [🟧]
                    ↓
        counts 4 → deletes 1 → back to 3
```

When it has too many, it prefers to delete Pods that are not running or not ready yet, then the newest. So your freshly created manual Pod is usually the one that goes. You'll prove it in [Lab 4](#lab-4-the-surprise-adoption).

The reverse is also true: create a matching Pod **before** the ReplicaSet, and the ReplicaSet adopts it and creates only 2 new ones.

### 🩺 Surprise 2: change a label, and the Pod leaves the set

If you change a running Pod's label (`app: web` → `app: debug`), the ReplicaSet stops counting it, sees only 2, and **creates a replacement**. The old Pod keeps running, now on its own.

Engineers use this on purpose to **quarantine** a misbehaving Pod for debugging, without hurting capacity. That's [Lab 5](#lab-5-quarantine-a-pod-for-debugging).

> 🔑 **Rule:** labels are an API, not decoration. Two different apps should never share the same label set in the same namespace.

---

## 5. The Reconcile Loop

The ReplicaSet controller runs inside **kube-controller-manager** (Day 3, component 04). For every ReplicaSet it does this, over and over:

```
        ┌──────────────────────────────────────────┐
        │  1. Read desired:  replicas = 3            │
        │  2. Count actual:  Pods matching selector  │
        │  3. Compare                                │
        │       actual = 3  → do nothing ✅          │
        │       actual < 3  → create from template ➕│
        │       actual > 3  → delete the extras ➖   │
        │  4. Update status (replicas, readyReplicas)│
        └──────────────────────────────────────────┘
                       ↻ repeat on every change
```

It doesn't poll on a timer. It **watches** the API server, so it reacts within a second or two of a Pod being deleted, added or relabeled.

This is the same thermostat idea from Day 7: you write `spec.replicas`, the controller writes `status.replicas`, and it keeps working until they match.

```bash
kubectl get rs web -n day8
# NAME   DESIRED   CURRENT   READY   AGE
# web    3         3         3       2m
```

| Column | Meaning |
|---|---|
| DESIRED | `spec.replicas`: what you asked for |
| CURRENT | Pods it currently owns |
| READY | of those, how many pass their readiness check |

---

## 6. Ownership: Who Does This Pod Belong To?

Every Pod a ReplicaSet creates or adopts gets an **ownerReference** pointing back to it:

```bash
kubectl get pod <pod-name> -n day8 -o jsonpath='{.metadata.ownerReferences[0].kind}/{.metadata.ownerReferences[0].name}{"\n"}'
# ReplicaSet/web
```

Ownership controls two things:

1. **Adoption:** a ReplicaSet only adopts Pods with **no** controller owner. It never steals Pods that belong to another ReplicaSet.
2. **Garbage collection:** delete the ReplicaSet and, by default, its Pods are deleted too.

| Command | What happens to the Pods |
|---|---|
| `kubectl delete rs web` | Deleted with it (default) |
| `kubectl delete rs web --cascade=orphan` | Keep running, now with **no owner** |

Recreate the ReplicaSet after an orphan delete and it simply **adopts** them again, with zero restarts. You'll try it in [Lab 6](#lab-6-orphan-and-re-adopt).

---

## 7. What a ReplicaSet Does NOT Do

Knowing the limits is what separates a beginner from someone ready for production.

| Myth | Reality |
|---|---|
| "It restarts crashed containers" | That's the **kubelet**. The ReplicaSet only cares whether the Pod **exists** |
| "It fixes broken Pods" | A Pod stuck in `ImagePullBackOff` or `CrashLoopBackOff` still **exists**, so the count is fine and nothing is replaced ([Broken #3](#10-break-and-fix)) |
| "Changing the image updates my app" | ❌ Editing `template` affects **only new Pods**. Existing Pods keep the old image ([Lab 7](#lab-7-the-image-update-trap)) |
| "It spreads Pods across nodes" | The **scheduler** places Pods. Spreading is configured with affinity or topology spread rules |
| "It load-balances traffic" | That's a **Service** (coming soon) |

That third row is the big one. It's the reason Deployments exist.

---

## 8. ReplicaSet vs Deployment

In real jobs you will **almost never** write a ReplicaSet by hand. You write a **Deployment**, and it creates ReplicaSets for you.

```
Deployment  ──manages──▶  ReplicaSet (web-7d4f9c8b6)  ──manages──▶  Pods
   │                                                     (web-7d4f9c8b6-x2k9p ...)
   └─ new image? creates a NEW ReplicaSet, scales it up,
      scales the old one down: a rolling update.
      Keeps old ReplicaSets around for rollback.
```

| | ReplicaSet | Deployment |
|---|---|---|
| Keeps N Pods running | ✅ | ✅ (through a ReplicaSet) |
| Self-healing | ✅ | ✅ |
| Scaling | ✅ | ✅ |
| Update the image with zero downtime | ❌ | ✅ rolling update |
| Roll back to the previous version | ❌ | ✅ `kubectl rollout undo` |
| Used directly in production | Rarely | ✅ Always |

> **So why learn ReplicaSets?** Because every Deployment runs on top of them. When `kubectl get rs` shows 4 old ReplicaSets, or a rollout is stuck at 2 of 3 Pods, you'll know exactly what you're looking at.

A Deployment also adds a `pod-template-hash` label to each ReplicaSet and its Pods, so two versions of the same app never count each other's Pods. You'll see it in [Lab 9](#lab-9-sneak-peek-a-deployment-creates-a-replicaset).

---

## 9. Hands-on Labs

### Before you start

You need a running cluster from [Day 4](../module-04-kind-kubectl/README.md). Then:

```bash
kubectl apply -f manifests/00-namespace.yaml
kubectl config set-context --current --namespace=day8   # so you can skip -n day8
```

> 💡 **Use two terminals.** In the second one, run `bash scripts/watch-rs.sh` and keep it open. You'll see every change live.

---

### Lab 1: Create your first ReplicaSet

```bash
kubectl apply -f manifests/01-replicaset.yaml
kubectl get rs
kubectl get pods --show-labels
```

✅ **Expected:** `DESIRED 3 CURRENT 3 READY 3`, and 3 Pods named `web-xxxxx`, each with `app=web`.

Look at the details and the events:

```bash
kubectl describe rs web
```

At the bottom you'll see `SuccessfulCreate` events: the controller creating each Pod.

---

### Lab 2: Self-healing

Delete one Pod and watch:

```bash
kubectl delete pod $(kubectl get pods -l app=web -o jsonpath='{.items[0].metadata.name}')
kubectl get pods -l app=web
```

✅ **Expected:** a new Pod with a different name and an age of a few seconds. Still 3 in total.

Now unleash chaos:

```bash
bash scripts/chaos.sh            # deletes a random Pod every 10s, 5 times
```

✅ **Expected:** every time a Pod dies, a new one appears within seconds. The ReplicaSet ends at 3.

🤔 **Think:** what if you delete all 3 at once? Try `kubectl delete pods -l app=web` and find out.

---

### Lab 3: Scale up and down

```bash
kubectl scale rs web --replicas=5
kubectl get pods -l app=web
kubectl scale rs web --replicas=2
kubectl get pods -l app=web
```

✅ **Expected:** 5 Pods, then 2. The extra Pods are terminated.

> ⚠️ `kubectl scale` changes the live object only. Your YAML file still says `replicas: 3`. The next `kubectl apply -f manifests/01-replicaset.yaml` sets it back to 3. In real teams, **change the file and apply**, so Git stays the source of truth.

```bash
kubectl apply -f manifests/01-replicaset.yaml    # back to 3
```

---

### Lab 4: The surprise (adoption)

Make sure the ReplicaSet has 3 Pods. Then create a manual Pod with the **same label**:

```bash
kubectl get pods -l app=web                  # 3 Pods
kubectl apply -f manifests/02-orphan-pod.yaml
kubectl get pods -l app=web
```

✅ **Expected:** `my-manual-pod` appears and is deleted within seconds. Back to 3.

```bash
kubectl get events --sort-by=.lastTimestamp | grep -i -E "SuccessfulDelete|my-manual-pod"
```

Now the safe version, with a different label:

```bash
kubectl apply -f manifests/03-safe-pod.yaml
kubectl get pods --show-labels
```

✅ **Expected:** `my-debug-pod` stays. The ReplicaSet ignores it because `app=web-debug` doesn't match.

🤔 **Think:** this answers today's quiz. What happens to a 4th Pod with `app: web`?

```bash
kubectl delete pod my-debug-pod
```

---

### Lab 5: Quarantine a Pod for debugging

Pick one Pod and change its label:

```bash
POD=$(kubectl get pods -l app=web -o jsonpath='{.items[0].metadata.name}')
kubectl label pod $POD app=quarantine --overwrite
kubectl get pods --show-labels
```

✅ **Expected:** 4 Pods in total. 3 with `app=web` (one is brand new) and your old Pod with `app=quarantine`, still running.

Check the owner:

```bash
kubectl get pod $POD -o jsonpath='{.metadata.ownerReferences}{"\n"}'
```

✅ **Expected:** empty. The ReplicaSet **released** it. You can now `kubectl exec` into it and investigate, while users are still served by 3 healthy Pods.

Clean up:

```bash
kubectl delete pod $POD
```

---

### Lab 6: Orphan and re-adopt

```bash
kubectl get pods -l app=web -o wide                 # note the names and ages
kubectl delete rs web --cascade=orphan
kubectl get rs                                      # gone
kubectl get pods -l app=web                         # Pods still running!
```

The Pods are orphans now. Bring the ReplicaSet back:

```bash
kubectl apply -f manifests/01-replicaset.yaml
kubectl get pods -l app=web
```

✅ **Expected:** the **same** Pod names and ages as before. Nothing was recreated: the new ReplicaSet adopted them.

---

### Lab 7: The image update trap

Change the image in the live ReplicaSet:

```bash
kubectl set image rs/web nginx=nginx:1.28-alpine
kubectl get rs web -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
kubectl get pods -l app=web -o custom-columns=NAME:.metadata.name,IMAGE:.spec.containers[0].image
```

✅ **Expected:** the template says `1.28`, but every running Pod still says `1.27`. **Nothing was updated.**

Now delete one Pod:

```bash
kubectl delete pod $(kubectl get pods -l app=web -o jsonpath='{.items[0].metadata.name}')
kubectl get pods -l app=web -o custom-columns=NAME:.metadata.name,IMAGE:.spec.containers[0].image
```

✅ **Expected:** the replacement runs `1.28`. The others still run `1.27`. You now have **mixed versions** in production. 😬

That's why you use a Deployment: it replaces Pods safely, one by one, and can roll back. Reset:

```bash
kubectl delete rs web
kubectl apply -f manifests/01-replicaset.yaml
```

---

### Lab 8: Set-based selectors

```bash
kubectl apply -f manifests/04-replicaset-set-based.yaml
kubectl get pods -l 'app=api,tier in (backend,worker)' --show-labels
```

✅ **Expected:** 2 Pods with `app=api,tier=backend`.

🤔 **Try:** change the template's `tier` to `frontend` and apply. What does the API server say? (Hint: it's the same rule as Broken #1.)

```bash
kubectl delete rs api
```

---

### Lab 9: Sneak peek: a Deployment creates a ReplicaSet

This is the command from the LinkedIn post, done the declarative way:

```bash
kubectl apply -f manifests/05-deployment.yaml
kubectl get deploy,rs,pods -l app=web-deploy --show-labels
```

✅ **Expected:**

- a Deployment `web-deploy`
- a ReplicaSet named `web-deploy-<hash>` that **you never wrote**
- 3 Pods named `web-deploy-<hash>-<random>`, each with a `pod-template-hash=<hash>` label

Follow the ownership chain:

```bash
RS=$(kubectl get rs -l app=web-deploy -o jsonpath='{.items[0].metadata.name}')
kubectl get rs $RS -o jsonpath='{.metadata.ownerReferences[0].kind}/{.metadata.ownerReferences[0].name}{"\n"}'
# Deployment/web-deploy
```

Now delete the ReplicaSet, not the Deployment:

```bash
kubectl delete rs $RS
kubectl get rs -l app=web-deploy
```

✅ **Expected:** a new ReplicaSet appears immediately. The Deployment heals its ReplicaSet, just as the ReplicaSet heals its Pods. **Controllers all the way down.**

Tomorrow's topic: rolling updates and rollbacks with Deployments. 👀

---

### Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace day8
```

---

## 10. Break and Fix

Apply each file, read the symptom, find the cause, fix it. Do them **one at a time**, and do #4 last (it adds a quota that blocks other labs).

```bash
kubectl apply -f manifests/00-namespace.yaml
kubectl apply -f broken/01-selector-mismatch.yaml
```

| # | File | Symptom |
|---|---|---|
| 1 | `01-selector-mismatch.yaml` | `apply` fails with an error |
| 2 | `02-missing-selector.yaml` | `apply` fails with an error |
| 3 | `03-bad-image.yaml` | `apply` works. `DESIRED 3 CURRENT 3 READY 0` |
| 4 | `04-quota-blocked.yaml` | `apply` works. Stuck at `CURRENT 1`, never 4. No Pending Pods |

Useful tools: `kubectl describe rs <name>`, `kubectl describe pod <name>`, `kubectl get events --sort-by=.lastTimestamp`.

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 Selector mismatch.** The API server rejects it: `selector` does not match template `labels`. The selector says `app: shop`, the template says `app: shopping`. Make them identical.

**#2 Missing selector.** Error: `spec.selector: Required value`. In `apps/v1`, `selector` is mandatory. Add:

```yaml
  selector:
    matchLabels:
      app: cart
```

**#3 Bad image.** `kubectl describe pod` shows `ErrImagePull` / `ImagePullBackOff`: the image is `ngnix`, not `nginx`. The ReplicaSet does nothing because the 3 Pods **exist**, so the count is satisfied. A ReplicaSet counts Pods; it doesn't judge their health. Fix the image, then delete the old Pods (remember Lab 7: changing the template doesn't touch existing Pods):

```bash
kubectl delete rs pay
# fix the image in the file, then:
kubectl apply -f broken/03-bad-image.yaml
```

**#4 Quota.** No Pod is Pending because the Pods are **never created**. The API server refuses them. Look at the ReplicaSet itself:

```bash
kubectl describe rs search      # Events: FailedCreate ... exceeded quota: tight-quota
kubectl get resourcequota tight-quota
```

Fix: raise the quota (`pods: "5"`) or lower `replicas`. Lesson: when Pods are "missing", check the **controller's events**, not just the Pods.

</details>

Clean up: `kubectl delete namespace day8`

---

## 11. Commands Cheat Sheet

| Task | Command |
|---|---|
| List ReplicaSets | `kubectl get rs` |
| Details + events | `kubectl describe rs <name>` |
| Pods with labels | `kubectl get pods --show-labels` |
| Pods of one ReplicaSet | `kubectl get pods -l app=web` |
| Scale | `kubectl scale rs <name> --replicas=5` |
| Who owns this Pod? | `kubectl get pod <p> -o jsonpath='{.metadata.ownerReferences[0].name}'` |
| Remove a Pod from the set | `kubectl label pod <p> app=quarantine --overwrite` |
| Delete the ReplicaSet, keep Pods | `kubectl delete rs <name> --cascade=orphan` |
| Field documentation | `kubectl explain rs.spec.selector` |
| Live view | `bash scripts/watch-rs.sh` |

---

## 12. Quiz and Interview Questions

### Self-check quiz

1. What are the 3 key fields in a ReplicaSet's `spec`?
2. A ReplicaSet wants 3 Pods with `app: web`. You create a 4th Pod with the same label. What happens?
3. You create a Pod with `app: web` **before** creating the ReplicaSet. How many new Pods does the ReplicaSet create?
4. Which component restarts a crashed container: the ReplicaSet or the kubelet?
5. You change the image in a ReplicaSet's template. What happens to the running Pods?
6. What does `--cascade=orphan` do?
7. Why does a Deployment add a `pod-template-hash` label?

<details>
<summary>Answers</summary>

1. `replicas`, `selector`, `template`.
2. The ReplicaSet adopts it, counts 4, and deletes one (usually the newest), back to 3.
3. 2. It adopts the existing orphan Pod and counts it.
4. The kubelet. The ReplicaSet only replaces Pods that are gone.
5. Nothing. Only new Pods use the new template.
6. Deletes the ReplicaSet but leaves its Pods running, with no owner.
7. So the ReplicaSets for different versions of the same app select different Pods and never count each other's.

</details>

### 🎤 Interview questions

- What's the difference between a ReplicaSet and a Deployment? When would you use a ReplicaSet directly?
- How does a ReplicaSet decide which Pods belong to it?
- A ReplicaSet shows `DESIRED 3 CURRENT 1` and there are no Pending Pods. Where do you look?
- How would you take one misbehaving Pod out of service to debug it, without reducing capacity?
- What is an ownerReference, and what is it used for?
- What was the ReplicationController, and why was it replaced? *(Hint: set-based selectors.)*

---

➡️ **Next:** Day 9: Deployments: rolling updates, rollbacks and zero-downtime releases.
