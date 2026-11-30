# Day 9: Deployments 🚀

> Friday, 8 PM. Peak dinner orders. The team ships **v2** of the app, and nobody notices. If v2 is buggy, one command brings v1 back in seconds. That's a **Deployment**: the object you'll write more than any other in a real Kubernetes job.

⏱️ **Time:** about 2 hours · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** beginner

🏠 [Course home](../README.md) · ⬅️ [Day 8: ReplicaSets](../module-08-replicasets/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: updating without downtime](#1-the-problem-updating-without-downtime)
2. [What is a Deployment?](#2-what-is-a-deployment)
3. [Anatomy of a Deployment](#3-anatomy-of-a-deployment)
4. [Rolling update, step by step](#4-rolling-update-step-by-step)
5. [maxSurge and maxUnavailable](#5-maxsurge-and-maxunavailable)
6. [Readiness: why "Running" is not enough](#6-readiness-why-running-is-not-enough)
7. [Revisions and rollback](#7-revisions-and-rollback)
8. [What triggers a rollout (and what doesn't)](#8-what-triggers-a-rollout-and-what-doesnt)
9. [RollingUpdate vs Recreate](#9-rollingupdate-vs-recreate)
10. [Hands-on labs](#10-hands-on-labs)
11. [Break and fix](#11-break-and-fix)
12. [Commands cheat sheet](#12-commands-cheat-sheet)
13. [Quiz and interview questions](#13-quiz-and-interview-questions)

---

## Files in This Folder

```
module-09-deployments/
├── README.md                         ← you are here
├── manifests/
│   ├── 00-namespace.yaml             ← namespace "day9" for all labs
│   ├── 01-deployment.yaml            ← production-style Deployment (every field explained)
│   ├── 02-service.yaml               ← Service used to send traffic during rollouts
│   └── 03-recreate.yaml              ← same app with the Recreate strategy
├── broken/                           ← 4 broken rollouts to debug (section 11)
│   ├── 01-selector-change.yaml
│   ├── 02-zero-zero.yaml
│   ├── 03-bad-readiness.yaml
│   └── 04-progress-deadline.yaml
└── scripts/
    ├── traffic.sh                    ← hits the app every 0.5s: proves zero downtime
    └── rollout-watch.sh              ← live view: Deployment, ReplicaSets, Pods, images
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-09-deployments`

---

## 1. The Problem: Updating Without Downtime

On Day 8 you hit the **image update trap**: change a ReplicaSet's image and nothing happens to running Pods. Delete them by hand and you get mixed versions, or downtime if you delete them all at once.

The old way of shipping a new version:

```
8:00 PM   Stop all servers
8:01 PM   Copy the new code
8:03 PM   Start again
8:05 PM   Back up... 5 minutes of "Something went wrong" for every hungry user 😰
8:10 PM   v2 has a bug. Repeat everything to go back. 😱
```

What you actually want:

- Replace Pods **gradually**, so some are always serving
- Send traffic only to Pods that are **ready**
- If the new version is bad, **stop** and **go back** fast
- Keep a **history** of what changed and when

A Deployment does all four.

---

## 2. What Is a Deployment?

A **Deployment** manages ReplicaSets, which manage Pods.

```
Deployment  web
   │
   ├── ReplicaSet  web-5d8b6c7f9   (v1, nginx 1.27)  ── 0 Pods   ← kept for rollback
   │
   └── ReplicaSet  web-7c9f4d8b2   (v2, nginx 1.28)  ── 4 Pods   ← live
                       └── web-7c9f4d8b2-x2k9p, ...
```

### 🍕 Think of a restaurant changing its chefs

The restaurant never closes. During the shift change, a new chef starts at one station, cooks a test dish, and only when it's good does an old chef leave. Station by station. If the new chefs keep burning food, the manager calls the old team back.

| Restaurant | Kubernetes |
|---|---|
| "Always 4 chefs cooking" | `replicas: 4` |
| New chef joins before an old one leaves | `maxSurge: 1` |
| Never fewer than 4 cooking | `maxUnavailable: 0` |
| The test dish | **readiness probe** |
| The old team, on call | the old **ReplicaSet**, scaled to 0 |
| "Call the old team back!" | `kubectl rollout undo` |

The Deployment controller (inside kube-controller-manager) does the swapping. The ReplicaSet controller still does the counting, exactly like Day 8.

---

## 3. Anatomy of a Deployment

Open [`manifests/01-deployment.yaml`](manifests/01-deployment.yaml). It looks like a ReplicaSet with extra fields for **how to update**:

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
  annotations:
    kubernetes.io/change-cause: "v1: first release (nginx 1.27)"
spec:
  replicas: 4
  revisionHistoryLimit: 5          # how many old ReplicaSets to keep
  progressDeadlineSeconds: 120     # give up waiting after 2 min with no progress
  minReadySeconds: 5               # new Pod must stay ready 5s to count
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 1
      maxUnavailable: 0
  selector:
    matchLabels:
      app: web
  template:                        # ← change this = new rollout
    metadata:
      labels:
        app: web
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          readinessProbe:
            httpGet: { path: /, port: 80 }
```

| Field | What it controls | Default |
|---|---|---|
| `replicas` | How many Pods | 1 |
| `selector` | Which Pods belong to it. **Immutable** after creation | required |
| `template` | What a Pod looks like. **Any change starts a rollout** | required |
| `strategy.type` | `RollingUpdate` or `Recreate` | `RollingUpdate` |
| `maxSurge` | Extra Pods allowed during an update | 25% |
| `maxUnavailable` | Pods allowed to be unavailable during an update | 25% |
| `minReadySeconds` | How long a new Pod must be ready before it counts | 0 |
| `progressDeadlineSeconds` | When to mark a stuck rollout as failed | 600 |
| `revisionHistoryLimit` | Old ReplicaSets kept for rollback | 10 |

Look up any field yourself: `kubectl explain deployment.spec.strategy.rollingUpdate`

---

## 4. Rolling Update, Step by Step

You run `kubectl set image deployment/web nginx=nginx:1.28-alpine`. With 4 replicas, `maxSurge: 1` and `maxUnavailable: 0`:

```
step   old RS (v1)        new RS (v2)        total   what happened
 1     🟦🟦🟦🟦                                4      start
 2     🟦🟦🟦🟦           🟩(not ready)        5      +1 new Pod (surge)
 3     🟦🟦🟦🟦           🟩                   5      new Pod passes readiness
 4     🟦🟦🟦             🟩                   4      −1 old Pod
 5     🟦🟦🟦             🟩🟩                  5      +1 new ...
 ...
 9     (scaled to 0)      🟩🟩🟩🟩               4      done ✅
```

At every step, **4 ready Pods** are serving users. The old ReplicaSet is not deleted. It's scaled to 0 and kept for rollback.

Under the hood, the Deployment controller is only doing one thing: **changing the `replicas` number** on two ReplicaSets, a little at a time. Everything you learned on Day 8 still applies.

---

## 5. maxSurge and maxUnavailable

These two knobs decide the **speed** and the **safety** of a rollout.

| Setting | Means | Higher value |
|---|---|---|
| `maxSurge` | How many Pods **above** `replicas` are allowed | Faster, but needs spare CPU/memory |
| `maxUnavailable` | How many Pods **below** `replicas` are allowed | Faster, but less capacity during the update |

Both can be a number (`1`) or a percentage (`25%`). With percentages, `maxSurge` rounds **up** and `maxUnavailable` rounds **down**.

Common choices:

| Goal | maxSurge | maxUnavailable | Effect with 4 replicas |
|---|---|---|---|
| Safest, never lose capacity | 1 | 0 | 5 Pods max, never fewer than 4 ready |
| Default | 25% | 25% | 5 Pods max, 3 ready min |
| Fast, cluster has room | 100% | 0 | Starts 4 new at once, then removes 4 old |
| No spare room in the cluster | 0 | 1 | Removes 1 old, then adds 1 new |

> ⚠️ Both can't be 0. Kubernetes would never be allowed to add or remove a Pod, so the rollout could never move. The API server rejects it ([Broken #2](#11-break-and-fix)).

---

## 6. Readiness: Why "Running" Is Not Enough

A container can be **Running** while the app inside is still starting, loading config, or broken.

A **readiness probe** is the "test dish": Kubernetes calls it every few seconds, and:

- Until it passes, the Pod gets **no traffic** from Services
- Until it passes, the Deployment **doesn't count** the Pod as available, so it **doesn't remove** an old one

That's what makes a bad release safe. If v2 never becomes ready, the rollout **stops**, and with `maxUnavailable: 0` your v1 Pods keep serving. 🛡️

```
kubectl get pods
NAME                   READY   STATUS    ← Running, but 0/1 READY = not getting traffic
web-7c9f4d8b2-x2k9p    0/1     Running
```

> 💡 No readiness probe = Kubernetes assumes "Running" means "ready". A slow-starting app then gets traffic too early and returns errors during every rollout. Always add one.

---

## 7. Revisions and Rollback

Every change to the `template` creates a **revision**, backed by its own ReplicaSet.

```bash
kubectl rollout history deployment/web
# REVISION  CHANGE-CAUSE
# 1         v1: first release (nginx 1.27)
# 2         v2: nginx 1.28
```

The `CHANGE-CAUSE` column comes from the `kubernetes.io/change-cause` annotation. Set it each time you release (in the YAML, or with `kubectl annotate`). Your future self at 2 AM will thank you.

Rolling back:

```bash
kubectl rollout undo deployment/web                    # to the previous revision
kubectl rollout undo deployment/web --to-revision=1    # to a specific one
```

Why it's fast: the old ReplicaSet still exists, so Kubernetes just does a rolling update **back** to its template. No rebuild, no image push.

> 🔢 After an undo, the restored revision gets a **new, higher number**. Rolling back from 2 to 1 gives you revision 3 (same template as 1), and 1 disappears from the list.

> ⚠️ Rollback restores the **Pod template only**: image, env vars, probes, resources. It doesn't undo database changes, and it doesn't change `replicas`.

---

## 8. What Triggers a Rollout (and What Doesn't)

| Change | New rollout? |
|---|---|
| Image, env var, command, probe, resources, labels in `template` | ✅ Yes |
| `kubectl rollout restart` (adds a timestamp to the template) | ✅ Yes |
| `replicas` (scaling) | ❌ No. The current ReplicaSet just scales |
| `strategy`, `minReadySeconds`, `revisionHistoryLimit` | ❌ No. Applies to the **next** rollout |
| A ConfigMap the Pods read | ❌ No. Restart them yourself with `rollout restart` |
| `selector` | ❌ Not allowed. Immutable in `apps/v1` |

---

## 9. RollingUpdate vs Recreate

| | RollingUpdate (default) | Recreate |
|---|---|---|
| How | Replace Pods gradually | Delete **all** old Pods, then create new ones |
| Downtime | None (with readiness probes) | ✅ Yes, a gap |
| Two versions running at once | Yes, briefly | Never |
| Use when | Almost always | Old and new versions **can't** run together (e.g. a schema change, a single-writer app) |

You'll measure the difference with real traffic in [Lab 7](#lab-7-recreate-see-the-downtime).

---

## 10. Hands-on Labs

### Before you start

You need a running cluster from [Day 4](../module-04-kind-kubectl/README.md). Then:

```bash
kubectl apply -f manifests/00-namespace.yaml
kubectl config set-context --current --namespace=day9   # so you can skip -n day9
```

> 💡 **Use two or three terminals.** Terminal 2: `bash scripts/rollout-watch.sh`. Terminal 3 (from Lab 3): `bash scripts/traffic.sh`.

---

### Lab 1: Create a Deployment and follow the chain

```bash
kubectl apply -f manifests/01-deployment.yaml -f manifests/02-service.yaml
kubectl rollout status deployment/web
kubectl get deploy,rs,pods --show-labels
```

✅ **Expected:**

- Deployment `web`: `READY 4/4`
- one ReplicaSet `web-<hash>`
- 4 Pods `web-<hash>-<random>`, each with `app=web` and `pod-template-hash=<hash>`

Follow the ownership chain upward:

```bash
POD=$(kubectl get pods -l app=web -o jsonpath='{.items[0].metadata.name}')
kubectl get pod $POD -o jsonpath='{.metadata.ownerReferences[0].kind}/{.metadata.ownerReferences[0].name}{"\n"}'
RS=$(kubectl get rs -l app=web -o jsonpath='{.items[0].metadata.name}')
kubectl get rs $RS -o jsonpath='{.metadata.ownerReferences[0].kind}/{.metadata.ownerReferences[0].name}{"\n"}'
```

✅ **Expected:** `ReplicaSet/web-<hash>`, then `Deployment/web`.

---

### Lab 2: Scale (no rollout)

```bash
kubectl scale deployment/web --replicas=6
kubectl get rs
kubectl rollout history deployment/web
kubectl scale deployment/web --replicas=4
```

✅ **Expected:** still **one** ReplicaSet, now with 6 Pods, and still only **revision 1**. Scaling never creates a revision.

---

### Lab 3: Rolling update with live traffic

Start traffic in terminal 3:

```bash
bash scripts/traffic.sh
# 14:20:01  200   nginx/1.27.x
# 14:20:02  200   nginx/1.27.x
```

In terminal 1, release v2:

```bash
kubectl set image deployment/web nginx=nginx:1.28-alpine
kubectl annotate deployment/web kubernetes.io/change-cause="v2: nginx 1.28" --overwrite
kubectl rollout status deployment/web
```

✅ **Expected:**

- `rollout-watch.sh`: the new ReplicaSet grows 1 → 4 while the old one shrinks 4 → 0
- `traffic.sh`: answers switch from `nginx/1.27.x` to `nginx/1.28.x` (mixed for a few seconds), and **not a single `DOWN` line**

```bash
kubectl get rs
```

✅ **Expected:** two ReplicaSets. The old one shows `DESIRED 0`. It's kept, not deleted.

---

### Lab 4: History and rollback

```bash
kubectl rollout history deployment/web
kubectl rollout history deployment/web --revision=2     # details of one revision
```

Pretend v2 is buggy and go back:

```bash
kubectl rollout undo deployment/web
kubectl rollout status deployment/web
kubectl rollout history deployment/web
```

✅ **Expected:** `traffic.sh` switches back to `nginx/1.27.x` with no `DOWN` lines. The history now shows revisions **2 and 3**: revision 1 was "renumbered" to 3.

Now go forward again to a specific revision:

```bash
kubectl rollout undo deployment/web --to-revision=2
```

---

### Lab 5: The quiz, live (an image that doesn't exist)

```bash
kubectl set image deployment/web nginx=nginx:1.28-alpne      # typo!
kubectl rollout status deployment/web --timeout=30s
kubectl get pods
```

✅ **Expected:**

- 4 old Pods `Running 1/1`, still serving (check `traffic.sh`: no `DOWN`)
- 1 new Pod in `ErrImagePull` / `ImagePullBackOff`
- `rollout status` times out: the rollout is **stuck**, not broken

That's quiz answer **B**. With `maxUnavailable: 0`, Kubernetes never removes an old Pod until a new one is ready, and this one never will be.

```bash
kubectl describe deployment web | grep -A4 Conditions
kubectl rollout undo deployment/web
```

🤔 **Think:** with the default `maxUnavailable: 25%`, how many old Pods would have been removed before it got stuck?

---

### Lab 6: Pause, batch changes, resume

Each template change normally starts a rollout. To ship several changes as **one** rollout:

```bash
kubectl rollout pause deployment/web
kubectl set image deployment/web nginx=nginx:1.27-alpine
kubectl set resources deployment/web -c nginx --limits=memory=96Mi
kubectl set env deployment/web APP_COLOR=blue
kubectl get rs                                  # nothing new yet
kubectl rollout resume deployment/web
kubectl rollout status deployment/web
kubectl rollout history deployment/web
```

✅ **Expected:** three changes, **one** new ReplicaSet and **one** new revision.

---

### Lab 7: Recreate: see the downtime

Keep `traffic.sh` running. Switch the strategy and the image at the same time:

```bash
kubectl apply -f manifests/03-recreate.yaml
kubectl set image deployment/web nginx=nginx:1.28-alpine
```

✅ **Expected:** in `rollout-watch.sh`, all 4 Pods terminate first, then 4 new ones start. In `traffic.sh`, a block of **`DOWN`** lines. That gap is what RollingUpdate saves you from.

Go back to rolling updates:

```bash
kubectl apply -f manifests/01-deployment.yaml
```

---

### Lab 8: Declarative updates (the way real teams work)

Edit [`manifests/01-deployment.yaml`](manifests/01-deployment.yaml):

- `image: nginx:1.28-alpine`
- `kubernetes.io/change-cause: "v2: nginx 1.28 (from Git)"`

Then:

```bash
kubectl diff -f manifests/01-deployment.yaml     # review first
kubectl apply -f manifests/01-deployment.yaml
kubectl rollout status deployment/web
```

✅ **Expected:** `diff` shows exactly the 2 lines you changed, then a normal zero-downtime rollout.

> 💡 In real jobs this file lives in Git. A pull request is reviewed, merged, and a CI/CD pipeline (or a GitOps tool like Argo CD) runs the `apply`. `kubectl set image` is for labs and emergencies.

Finally, restart every Pod without changing anything (common after a ConfigMap change):

```bash
kubectl rollout restart deployment/web
```

---

### Lab 9: Play with the knobs

Try each setting, run `kubectl rollout restart deployment/web`, and watch `rollout-watch.sh`:

```bash
kubectl patch deployment web -p '{"spec":{"strategy":{"rollingUpdate":{"maxSurge":"100%","maxUnavailable":0}}}}'
kubectl rollout restart deployment/web          # 4 new at once, then 4 old removed

kubectl patch deployment web -p '{"spec":{"strategy":{"rollingUpdate":{"maxSurge":0,"maxUnavailable":1}}}}'
kubectl rollout restart deployment/web          # remove 1, add 1, never more than 4
```

🤔 **Think:** which setting would you pick on a cluster with almost no free memory? Which one for the fastest safe release?

---

### Clean up

```bash
# press Ctrl+C in the traffic.sh and rollout-watch.sh terminals
kubectl config set-context --current --namespace=default
kubectl delete namespace day9
```

---

## 11. Break and Fix

Do them one at a time, in a fresh `day9` namespace:

```bash
kubectl delete namespace day9 --ignore-not-found
kubectl apply -f manifests/00-namespace.yaml
```

| # | File | Setup | Symptom |
|---|---|---|---|
| 1 | `01-selector-change.yaml` | apply `manifests/01-deployment.yaml` first | `apply` fails with an error |
| 2 | `02-zero-zero.yaml` | none | `apply` fails with an error |
| 3 | `03-bad-readiness.yaml` | apply `manifests/01-deployment.yaml` first, wait 4/4 | `rollout status` hangs. New Pod `Running` but `0/1` |
| 4 | `04-progress-deadline.yaml` | none | after ~60s, `rollout status` exits with "exceeded its progress deadline" |

Useful tools: `kubectl rollout status`, `kubectl describe deployment <name>`, `kubectl describe pod <name>`, `kubectl get events --sort-by=.lastTimestamp`.

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 Selector change.** Error: `spec.selector: ... field is immutable`. A Deployment's selector can't change after creation, because it would lose track of its own Pods. Either keep the old selector (and add new labels alongside it), or create a new Deployment with a new name and delete the old one.

**#2 maxSurge 0 and maxUnavailable 0.** Error: `may not be 0 when maxSurge is 0`. Kubernetes could never add a Pod (no surge) or remove one (no unavailability), so a rollout could never progress. Set `maxSurge: 1`.

**#3 Bad readiness probe.** The probe checks `/healthz` on port `8080`, but nginx listens on `80` and has no `/healthz`. The new Pod runs but never becomes ready, so it gets no traffic and the rollout waits. Because `maxUnavailable: 0`, all 4 old Pods keep serving: **the probe protected your users**.

```bash
kubectl describe pod <new-pod>        # Readiness probe failed: ... connection refused
kubectl rollout undo deployment/web   # immediate fix
```

Then correct the probe (`path: /`, `port: 80`) and release again.

**#4 Progress deadline.** The image is `nginx:1.27-alpne` (typo). After `progressDeadlineSeconds` (60s here) with no progress, Kubernetes sets the condition:

```bash
kubectl describe deployment shop | grep -A4 Conditions
# Progressing   False   ProgressDeadlineExceeded
```

Kubernetes does **not** roll back by itself. The condition is a signal for you, or your CI/CD pipeline (`kubectl rollout status` exits non-zero), to act. Fix the image and apply, or `kubectl rollout undo`.

</details>

Clean up: `kubectl delete namespace day9`

---

## 12. Commands Cheat Sheet

| Task | Command |
|---|---|
| Create from a file | `kubectl apply -f deployment.yaml` |
| Quick create (labs) | `kubectl create deployment web --image=nginx --replicas=3` |
| See everything | `kubectl get deploy,rs,pods -l app=web` |
| Scale | `kubectl scale deployment/web --replicas=5` |
| Update the image | `kubectl set image deployment/web nginx=nginx:1.28-alpine` |
| Record why | `kubectl annotate deployment/web kubernetes.io/change-cause="..." --overwrite` |
| Watch a rollout | `kubectl rollout status deployment/web` |
| History | `kubectl rollout history deployment/web` |
| Roll back | `kubectl rollout undo deployment/web [--to-revision=N]` |
| Pause / resume | `kubectl rollout pause deployment/web` / `resume` |
| Restart all Pods | `kubectl rollout restart deployment/web` |
| Preview a change | `kubectl diff -f deployment.yaml` |
| Field docs | `kubectl explain deployment.spec.strategy` |

---

## 13. Quiz and Interview Questions

### Self-check quiz

1. What does a Deployment manage directly: Pods or ReplicaSets?
2. You update the image to a tag that doesn't exist. With `maxSurge: 1` and `maxUnavailable: 0`, what happens?
3. Why is `kubectl rollout undo` so fast?
4. Does `kubectl scale` create a new revision?
5. Why can't `maxSurge` and `maxUnavailable` both be 0?
6. A new Pod shows `Running` but `0/1` ready. Does it get traffic? Does the rollout continue?
7. When would you choose `Recreate` over `RollingUpdate`?
8. A rollout exceeds its progress deadline. Does Kubernetes roll back automatically?

<details>
<summary>Answers</summary>

1. ReplicaSets. The ReplicaSets manage the Pods.
2. One new Pod is stuck in `ImagePullBackOff`. The rollout stops. All old Pods keep serving.
3. The old ReplicaSet still exists (scaled to 0), so Kubernetes just scales it back up and the new one down.
4. No. Only changes to the Pod `template` create revisions.
5. Kubernetes could neither add a new Pod nor remove an old one, so the rollout could never move.
6. No traffic, and the rollout waits. It won't remove an old Pod for it.
7. When old and new versions must never run at the same time.
8. No. It marks the Deployment `Progressing=False` (`ProgressDeadlineExceeded`). You or your pipeline must act.

</details>

### 🎤 Interview questions

- Explain what happens, step by step, when you run `kubectl set image` on a Deployment.
- What's the relationship between a Deployment, a ReplicaSet and a Pod?
- How do you achieve a zero-downtime deployment in Kubernetes? What can still cause downtime?
- A rollout is stuck. How do you find out why, and what are your options?
- How would you roll back a bad release? What does a rollback **not** undo?
- What's the difference between `maxSurge` and `maxUnavailable`? How would you tune them for a cluster with little spare capacity?
- How do blue-green and canary releases differ from a rolling update? *(Hint: research them. Plain Deployments only do rolling and recreate.)*

---

➡️ **Next:** Day 10: Services: how users actually reach these Pods.
