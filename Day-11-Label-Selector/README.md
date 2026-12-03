# Day 11: Labels, Selectors and Annotations 🏷️

> Services find Pods by label (Day 10). ReplicaSets count Pods by label (Day 8). Deployments, scheduling, monitoring, cost reports: all of it runs on **labels**. Today you learn to design them well, select anything in one command, and use **annotations** for everything that isn't for selecting.

⏱️ **Time:** about 90 minutes · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** beginner

🏠 [Course home](../README.md) · ⬅️ [Day 10: Services](../module-10-services/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: 500 Pods, find the right ones](#1-the-problem-500-pods-find-the-right-ones)
2. [Labels: tags you can search](#2-labels-tags-you-can-search)
3. [The rules for keys and values](#3-the-rules-for-keys-and-values)
4. [Selectors: asking questions with labels](#4-selectors-asking-questions-with-labels)
5. [Who uses selectors?](#5-who-uses-selectors)
6. [Annotations: sticky notes](#6-annotations-sticky-notes)
7. [Labels vs annotations](#7-labels-vs-annotations)
8. [Designing labels like a pro](#8-designing-labels-like-a-pro)
9. [Hands-on labs](#9-hands-on-labs)
10. [Break and fix](#10-break-and-fix)
11. [Commands cheat sheet](#11-commands-cheat-sheet)
12. [Quiz and interview questions](#12-quiz-and-interview-questions)

---

## Files in This Folder

```
module-11-labels-selectors-annotations/
├── README.md                          ← you are here
├── manifests/
│   ├── 00-namespace.yaml              ← namespace "day11" (with its own labels)
│   ├── 01-shop-pods.yaml              ← 8 tiny Pods with 5 labels each: the playground
│   ├── 02-recommended-labels.yaml     ← app.kubernetes.io/* labels + annotations, done right
│   ├── 03-annotations.yaml            ← a Pod covered in sticky notes
│   ├── 04-node-selector.yaml          ← Pods that only run on nodes labelled disktype=ssd
│   └── 05-canary.yaml                 ← a canary release using only labels
├── broken/                            ← 4 label mistakes to debug (section 10)
│   ├── 01-invalid-label.yaml
│   ├── 02-annotation-selector.yaml
│   ├── 03-node-selector-pending.yaml
│   └── 04-version-in-selector.yaml
└── scripts/
    ├── label-grid.sh                  ← Pods with their labels as columns
    └── selector-challenge.sh          ← 8 questions: type the selector, get it checked
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-11-labels-selectors-annotations`

---

## 1. The Problem: 500 Pods, Find the Right Ones

A real cluster at a mid-size company:

```
$ kubectl get pods -A | wc -l
512
```

Your manager asks:

- "Restart all **payments** Pods in **staging**."
- "How many **production** Pods is the **storefront team** running?"
- "Which Pods are still on **version v1**?"

Pod names like `backend-7c9f4d8b2-x2k9p` don't answer any of this. Scrolling through 512 lines doesn't either.

**Labels** do. One command answers each question:

```bash
kubectl get pods -A -l team=payments,env=staging
kubectl get pods -A -l team=storefront,env=prod --no-headers | wc -l
kubectl get pods -A -l version=v1
```

---

## 2. Labels: Tags You Can Search

A **label** is a `key: value` pair attached to any Kubernetes object: Pods, Deployments, Services, Nodes, even Namespaces.

```yaml
metadata:
  name: backend-prod-1
  labels:
    app: backend
    env: prod
    tier: api
    version: v2
    team: payments
```

### 🛒 Think of a supermarket

Every product has tags: **brand**, **category**, **price range**, **veg / non-veg**. You don't search for "item #48213". You filter: *category = snacks, veg, under ₹50*.

| Supermarket | Kubernetes |
|---|---|
| Tags on a product | Labels on an object |
| "Show me veg snacks under ₹50" | A selector: `tier=api,env=prod` |
| The shelf label for a section | A Service picking its Pods |
| The note on the box: "fragile, keep upright" | An annotation |

Key facts:

- An object can have **many** labels. Each **key** appears only once per object.
- Labels mean **nothing** to Kubernetes by themselves. They matter only when something **selects** on them.
- You can add, change and remove labels any time, on running objects, without a restart.

---

## 3. The Rules for Keys and Values

Kubernetes checks every label. Break a rule and `apply` fails.

```
        prefix (optional)        name
   ┌─────────────────────┐ ┌────────────┐
   app.kubernetes.io      /   name           :   orders
                                                 └─ value ─┘
```

| Part | Rules |
|---|---|
| **Name** | Required. Up to **63** characters. Letters, digits, `-`, `_`, `.`. Must start and end with a letter or digit |
| **Prefix** | Optional. A DNS name (like `techudaan.in`) up to 253 characters, followed by `/` |
| **Value** | Up to **63** characters, same characters as the name. Can be empty |

| ✅ Valid | ❌ Invalid | Why |
|---|---|---|
| `env: prod` | `env: "production server"` | Spaces not allowed |
| `version: "2.4.1"` | `owner: "sandeep@example.com"` | `@` not allowed |
| `techudaan.in/team: payments` | `team: "-payments"` | Must start with a letter or digit |
| `release: "2026-12"` | `released: "2026-12-03 10:30"` | Space and `:` not allowed |

> 🔒 The prefixes `kubernetes.io/` and `k8s.io/` are reserved for Kubernetes itself. Use your own domain for your own labels, like `techudaan.in/cost-center`.

> 💡 **Quote numbers and booleans.** `day: 11` or `canary: true` is a number or a boolean in YAML, but label values must be strings. Write `day: "11"` and `canary: "true"`.

---

## 4. Selectors: Asking Questions With Labels

A **label selector** is a filter. Every object that matches **all** the conditions is selected.

### Equality-based

| Selector | Matches |
|---|---|
| `env=prod` | `env` is `prod` (`==` works too) |
| `env!=prod` | `env` is not `prod`, **including objects with no `env` label at all** ⚠️ |
| `app=backend,env=prod` | both conditions (comma means **AND**) |

### Set-based

| Selector | Matches |
|---|---|
| `env in (dev,staging)` | `env` is `dev` **or** `staging` |
| `env notin (prod)` | `env` isn't `prod`, also objects with no `env` label |
| `team` | the `team` label exists, any value |
| `!team` | the `team` label doesn't exist |

Mix them freely:

```bash
kubectl get pods -l 'team in (payments,platform),env=prod,version!=v1'
```

> 💡 Use single quotes around selectors with spaces, brackets or `!`, so your shell doesn't eat them.

> ⚠️ There's no **OR** between different keys. "env is prod OR team is payments" needs two commands.

### In YAML

Older objects (Service) use a plain map, which is equality only. Newer ones (Deployment, ReplicaSet, Job, DaemonSet, NetworkPolicy) also accept expressions:

```yaml
selector:
  matchLabels:                 # equality, joined with AND
    app: backend
  matchExpressions:            # set-based, also joined with AND
    - key: env
      operator: In             # In, NotIn, Exists, DoesNotExist
      values: ["prod", "staging"]
```

### Not the same: field selectors

Labels are things **you** add. **Field selectors** filter on built-in fields that Kubernetes fills in:

```bash
kubectl get pods --field-selector status.phase=Running
kubectl get pods -A --field-selector spec.nodeName=techudaan-worker
```

---

## 5. Who Uses Selectors?

You've already met most of them:

| Who | Selects | Field | Day |
|---|---|---|---|
| **ReplicaSet** | Pods to count | `spec.selector` | 8 |
| **Deployment** | its ReplicaSets and Pods | `spec.selector` (immutable) | 9 |
| **Service** | Pods that get traffic | `spec.selector` (equality only) | 10 |
| **Scheduler** | Nodes a Pod may run on | `nodeSelector`, node affinity | today, Lab 7 |
| **NetworkPolicy** | Pods allowed to talk | `podSelector` | coming soon |
| **PodDisruptionBudget** | Pods to protect during maintenance | `spec.selector` | coming soon |
| **You, with kubectl** | anything | `-l` | today |
| Monitoring, logging, cost tools | anything | their own config | real jobs |

That's why a label typo is dangerous: it silently changes what all of these see.

---

## 6. Annotations: Sticky Notes

An **annotation** is also a `key: value` pair in `metadata`, but **nothing can select on it**. It's information **about** the object.

```yaml
metadata:
  annotations:
    techudaan.in/owner: "payments-team@example.com"
    techudaan.in/runbook: "https://wiki.example.com/runbooks/orders"
    kubernetes.io/change-cause: "orders 2.4.1: faster checkout"
```

Annotation **values** have none of the label rules: spaces, `@`, URLs, JSON and even multiple lines are fine. Keys follow the same rules as label keys. All of an object's annotations together can be up to 256 KB.

### Who writes annotations?

**You**, for people:

- owner, team email, on-call channel
- runbook or docs link
- git commit, build number, ticket ID

**Kubernetes and kubectl**, for themselves. You've already seen these:

| Annotation | Written by | Used for |
|---|---|---|
| `kubectl.kubernetes.io/last-applied-configuration` | `kubectl apply` | Working out what changed (Day 7) |
| `deployment.kubernetes.io/revision` | Deployment controller | Revision number of each ReplicaSet (Day 9) |
| `kubernetes.io/change-cause` | you | `CHANGE-CAUSE` in `rollout history` (Day 9) |
| `kubectl.kubernetes.io/restartedAt` | `kubectl rollout restart` | Changes the template to restart Pods (Day 9) |

**Tools**, as settings: ingress controllers, cert-manager, Prometheus and cloud load balancers read annotations to configure themselves. For example, on AWS a Service annotation chooses which kind of load balancer to create.

---

## 7. Labels vs Annotations

| | Labels | Annotations |
|---|---|---|
| Purpose | **Identify and select** | **Describe and configure** |
| Can be selected with `-l` or a selector | ✅ Yes | ❌ No |
| Value | Max 63 chars, no spaces | Anything: long text, URLs, JSON |
| Typical examples | `app`, `env`, `tier`, `version`, `team` | owner, runbook, git commit, tool settings |
| Changing one can affect traffic | ✅ Yes (Services, ReplicaSets) | Only if a tool reads it |

**Quick test:** *Will anything ever need to filter or group by this?* Yes → label. No → annotation.

---

## 8. Designing Labels Like a Pro

### Use the recommended labels

Kubernetes documents a standard set. Helm, Argo CD and many dashboards understand them:

| Label | Example | Meaning |
|---|---|---|
| `app.kubernetes.io/name` | `orders` | The app's name |
| `app.kubernetes.io/instance` | `orders-prod` | This particular copy of it |
| `app.kubernetes.io/version` | `"2.4.1"` | The app's version |
| `app.kubernetes.io/component` | `backend` | Its role |
| `app.kubernetes.io/part-of` | `techudaan-shop` | The bigger product |
| `app.kubernetes.io/managed-by` | `helm` | The tool managing it |

See them all in [`manifests/02-recommended-labels.yaml`](manifests/02-recommended-labels.yaml). Short labels like `app: web` are fine for labs and small teams. **Pick one style per team and stick to it.**

### Five rules from real projects

1. **Keep selectors small and stable.** Select on `name` + `instance`. Never put `version` in a Deployment's selector: you can't change it later ([Broken #4](#10-break-and-fix)).
2. **Put more labels on Pods than in selectors.** Extra labels (version, team, tier) are free to change and great for filtering.
3. **Never let two apps share the same label set** in one namespace. Remember Day 8's surprise adoption.
4. **Agree on names and values.** `env=prod` in one team and `environment=production` in another breaks every report.
5. **Secrets don't go in labels or annotations.** Anyone who can read the object can read them.

---

## 9. Hands-on Labs

### Before you start

You need a running cluster from [Day 4](../module-04-kind-kubectl/README.md). A multi-node kind cluster is best for Lab 7.

```bash
kubectl apply -f manifests/00-namespace.yaml -f manifests/01-shop-pods.yaml
kubectl config set-context --current --namespace=day11   # so you can skip -n day11
kubectl get pods
```

✅ **Expected:** 8 Pods: `frontend-prod-1`, `backend-staging-1`, `db-dev-1` and more, all `Running`.

---

### Lab 1: See the labels

```bash
kubectl get pods --show-labels
bash scripts/label-grid.sh
```

✅ **Expected:** `--show-labels` crams them into one column. The grid script (it uses `-L app,env,tier,version,team`) shows one column per label, which is much easier to read.

Labels exist on other objects too:

```bash
kubectl get namespace day11 --show-labels
kubectl get nodes --show-labels
```

The nodes already have labels set by Kubernetes, like `kubernetes.io/hostname`, `kubernetes.io/os` and `kubernetes.io/arch`.

---

### Lab 2: Select with equality and sets

```bash
bash scripts/label-grid.sh 'env=prod'
bash scripts/label-grid.sh 'app=backend,env=prod'
bash scripts/label-grid.sh 'env in (dev,staging)'
bash scripts/label-grid.sh 'team notin (platform)'
bash scripts/label-grid.sh 'version!=v1,tier!=data'
```

✅ **Expected:** 5, 2, 3, 6 and 5 Pods.

Now the trap with `!=`:

```bash
kubectl run nolabels --image=registry.k8s.io/pause:3.10
kubectl get pods -l 'env!=prod'
```

✅ **Expected:** `nolabels` shows up too: it has no `env` label, so "not prod" is true. To mean "has env, and it's not prod":

```bash
kubectl get pods -l 'env,env!=prod'
kubectl delete pod nolabels
```

---

### Lab 3: The selector challenge 🎯

```bash
bash scripts/selector-challenge.sh
```

8 questions, like *"Pods owned by team payments or platform, but only in prod"*. Type a selector; the script runs it and tells you if you picked exactly the right Pods. Type `skip` to see an answer.

Aim for 8/8 before moving on.

---

### Lab 4: Add, change and remove labels

```bash
kubectl label pod db-dev-1 backup=daily                    # add
kubectl label pod db-dev-1 backup=weekly                   # ❌ error: already set
kubectl label pod db-dev-1 backup=weekly --overwrite       # change
kubectl get pod db-dev-1 -L backup
kubectl label pod db-dev-1 backup-                         # remove (note the -)
```

Label many objects at once with a selector:

```bash
kubectl label pods -l env=prod oncall=true
kubectl get pods -l oncall=true
kubectl label pods -l env=prod oncall-
```

✅ **Expected:** 5 Pods get `oncall=true` in one command, then lose it.

> ⚠️ On Pods managed by a Deployment, changing a label the selector uses takes the Pod **out** of its ReplicaSet (Day 8, quarantine). Changing other labels is safe.

---

### Lab 5: Act on a group

Selectors work with most kubectl commands, not just `get`:

```bash
kubectl get pods -l team=payments -o name
kubectl describe pods -l app=db | grep -E "^Name:|^Labels" -A1
kubectl delete pods -l env=dev --dry-run=client       # what WOULD be deleted
```

✅ **Expected:** the dry run lists `frontend-dev-1` and `db-dev-1`, and deletes nothing.

> 💡 Always run `get -l <selector>` (or `--dry-run=client`) before `delete -l <selector>`. A selector that's too wide deletes more than you meant.

---

### Lab 6: Annotations

```bash
kubectl apply -f manifests/03-annotations.yaml
kubectl describe pod notes-demo | sed -n '/Annotations/,/Status/p'
kubectl get pod notes-demo -o jsonpath='{.metadata.annotations.techudaan\.in/owner}{"\n"}'
```

Add and remove one:

```bash
kubectl annotate pod notes-demo techudaan.in/ticket="JIRA-1234"
kubectl annotate pod notes-demo techudaan.in/ticket-
```

Now prove they can't be selected:

```bash
kubectl get pods -l techudaan.in/owner=sandeep
```

✅ **Expected:** `No resources found`. Annotations are invisible to selectors.

Find the annotations kubectl wrote for you:

```bash
kubectl get pod notes-demo -o jsonpath='{.metadata.annotations}' | tr ',' '\n' | cut -c1-90
```

✅ **Expected:** `kubectl.kubernetes.io/last-applied-configuration` is there: you never wrote it.

---

### Lab 7: Labels on nodes (nodeSelector)

```bash
kubectl apply -f manifests/04-node-selector.yaml
kubectl get pods -l app=fast-cache
```

✅ **Expected:** `Pending`. No node has `disktype=ssd`. See why:

```bash
kubectl describe pod -l app=fast-cache | grep -A3 Events
# ... 0/3 nodes are available: ... didn't match Pod's node affinity/selector
```

Label one node (a worker if you have one):

```bash
NODE=$(kubectl get nodes -o name | grep worker | head -1); NODE=${NODE:-$(kubectl get nodes -o name | head -1)}
kubectl label $NODE disktype=ssd
kubectl get pods -l app=fast-cache -o wide
```

✅ **Expected:** both Pods start, **on that node only**. Clean up the node label (it's not in a namespace, so deleting `day11` won't remove it):

```bash
kubectl delete deployment fast-cache
kubectl label $NODE disktype-
```

---

### Lab 8: A canary release with nothing but labels 🐤

```bash
kubectl apply -f manifests/05-canary.yaml
kubectl rollout status deployment/web-stable
kubectl rollout status deployment/web-canary
kubectl get pods -l app=web -L track
```

✅ **Expected:** 3 Pods with `track=stable`, 1 with `track=canary`. The Service selects only `app=web`, so it uses all 4.

Send 40 requests:

```bash
kubectl exec client -- sh -c 'for i in $(seq 40); do curl -s http://web; done' | cut -d' ' -f1-2 | sort | uniq -c
```

✅ **Expected:** roughly 30 `v1 stable` and 10 `v2 canary`. About 25% of users try the new version. 🧪

The canary looks good? Send **everyone** to v2 by changing one selector:

```bash
kubectl patch service web -p '{"spec":{"selector":{"app":"web","track":"canary"}}}'
kubectl exec client -- sh -c 'for i in $(seq 20); do curl -s http://web; done' | cut -d' ' -f1-2 | sort | uniq -c
```

✅ **Expected:** 20 × `v2 canary`. Something wrong? Switch back instantly:

```bash
kubectl patch service web -p '{"spec":{"selector":{"app":"web","track":"stable"}}}'
```

That's the core idea behind canary and blue-green releases. Tools like Argo Rollouts and service meshes automate it, but underneath it's still **labels and selectors**.

---

### Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace day11
```

---

## 10. Break and Fix

```bash
kubectl apply -f manifests/00-namespace.yaml
```

| # | File | Symptom |
|---|---|---|
| 1 | `01-invalid-label.yaml` | `apply` fails with an error |
| 2 | `02-annotation-selector.yaml` | Pod `Running`, but the Service has **no endpoints** |
| 3 | `03-node-selector-pending.yaml` | Pod stays `Pending` forever, though the cluster has free CPU and memory |
| 4 | `04-version-in-selector.yaml` | First apply works. Changing `v1` to `v2` in both places and applying again fails |

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 Invalid label values.** `"Sandeep Kumar"` has a space, and `"2026-12-03 10:30"` has a space and a `:`. Label values allow only letters, digits, `-`, `_` and `.`. This is information, not something to select on, so move both to **annotations**:

```yaml
  labels:
    app: checkout
  annotations:
    techudaan.in/owner: "Sandeep Kumar"
    techudaan.in/released: "2026-12-03 10:30"
```

**#2 Annotation used as a label.** The Pod has `app: billing` under `annotations`, but Services select on **labels**. Nothing matches, so there are no endpoints, and no error. Move `app: billing` to `metadata.labels`. Check with `kubectl get pods --show-labels`.

**#3 No node has the label.**

```bash
kubectl describe pod -l app=ml-trainer | grep -A3 Events     # didn't match Pod's node affinity/selector
kubectl get nodes -L accelerator                               # empty column
```

Either label a node that really has a GPU (`kubectl label node <name> accelerator=nvidia-gpu`), or remove the `nodeSelector`. In real clusters, GPU nodes usually get these labels automatically from the cloud or a device plugin.

**#4 Version in the selector.** Error: `spec.selector: ... field is immutable`. A Deployment's selector can never change, so putting `version` in it means you can't release v2 under the same Deployment. Keep `version` as a Pod label **only**:

```yaml
  selector:
    matchLabels:
      app: reports            # small and stable
  template:
    metadata:
      labels:
        app: reports
        version: v1           # free to change every release
```

To fix the running object: `kubectl delete deployment reports`, correct the file, apply again.

</details>

Clean up: `kubectl delete namespace day11`

---

## 11. Commands Cheat Sheet

| Task | Command |
|---|---|
| Show labels | `kubectl get pods --show-labels` |
| Labels as columns | `kubectl get pods -L app,env,team` |
| Select | `kubectl get pods -l app=backend,env=prod` |
| Set-based select | `kubectl get pods -l 'env in (dev,staging),!canary'` |
| Add a label | `kubectl label pod <p> env=prod` |
| Change a label | `kubectl label pod <p> env=staging --overwrite` |
| Remove a label | `kubectl label pod <p> env-` |
| Label many | `kubectl label pods -l app=web team=storefront` |
| Label a node | `kubectl label node <n> disktype=ssd` |
| Add an annotation | `kubectl annotate pod <p> techudaan.in/owner=sandeep` |
| Remove an annotation | `kubectl annotate pod <p> techudaan.in/owner-` |
| Read one annotation | `kubectl get pod <p> -o jsonpath='{.metadata.annotations.techudaan\.in/owner}'` |
| Filter by built-in fields | `kubectl get pods --field-selector status.phase=Running` |
| Safe bulk delete | `kubectl delete pods -l env=dev --dry-run=client` first |

---

## 12. Quiz and Interview Questions

### Self-check quiz

1. What's the main difference between a label and an annotation?
2. Is `owner: "Sandeep Kumar"` a valid label? Why or why not?
3. Which Pods does `env!=prod` select?
4. How do you select Pods where `env` is `dev` or `staging`?
5. A Pod has `app: billing` as an annotation. Will a Service with selector `app: billing` find it?
6. Why should `version` not be in a Deployment's selector?
7. How do you remove the label `backup` from a Pod?
8. A Pod with `nodeSelector: disktype: ssd` is Pending. What do you check?

<details>
<summary>Answers</summary>

1. Labels can be selected on; annotations can't. Annotations hold information for people and tools.
2. No. Label values can't contain spaces. Use an annotation.
3. Pods where `env` is anything except `prod`, **plus** Pods with no `env` label at all.
4. `-l 'env in (dev,staging)'`
5. No. Services select on labels only.
6. A Deployment's selector is immutable, so you couldn't release a new version under the same Deployment.
7. `kubectl label pod <name> backup-`
8. Whether any node has that label: `kubectl get nodes -L disktype`. Then `kubectl describe pod` for the scheduler's message.

</details>

### 🎤 Interview questions

- What are labels and selectors, and which Kubernetes objects depend on them?
- Labels or annotations: where would you store a team's email? A git commit hash? The environment name? Why?
- What's the difference between equality-based and set-based selectors? Which objects support each?
- What label scheme would you propose for a company with 20 teams and 3 environments?
- How can you do a canary release with plain Deployments and a Service?
- What's the difference between a label selector and a field selector?
- What happens if two Deployments in the same namespace select overlapping Pods?

---

➡️ **Next:** Day 12: ConfigMaps and Secrets: configuring your app without rebuilding the image.
