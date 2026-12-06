# Day 19: Scheduling 🧭

> Every Pod you've created so far landed on "some node". Who chose it, and how do **you** take control? Today: the scheduler's two-step decision, **node affinity** ("only SSD nodes"), **pod affinity and anti-affinity** ("never two replicas on one node"), **taints and tolerations** ("keep everyone off the GPU node"), **topology spread** ("evenly across zones") and **priority and preemption** ("payments beats the batch job").

⏱️ **Time:** about 2 hours · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** intermediate

🏠 [Course home](../README.md) · ⬅️ [Day 18: Requests, Limits & QoS](../module-18-requests-limits-qos/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: "some node" isn't good enough](#1-the-problem-some-node-isnt-good-enough)
2. [How the scheduler decides: filter, score, bind](#2-how-the-scheduler-decides-filter-score-bind)
3. [The toolbox at a glance](#3-the-toolbox-at-a-glance)
4. [nodeSelector and node affinity](#4-nodeselector-and-node-affinity)
5. [Pod affinity and anti-affinity](#5-pod-affinity-and-anti-affinity)
6. [Taints and tolerations](#6-taints-and-tolerations)
7. [Topology spread constraints](#7-topology-spread-constraints)
8. [Priority and preemption](#8-priority-and-preemption)
9. [Required vs preferred: hard vs soft](#9-required-vs-preferred-hard-vs-soft)
10. [Hands-on labs](#10-hands-on-labs)
11. [Break and fix](#11-break-and-fix)
12. [Debugging a Pending Pod](#12-debugging-a-pending-pod)
13. [Commands cheat sheet](#13-commands-cheat-sheet)
14. [Quiz and interview questions](#14-quiz-and-interview-questions)

---

## Files in This Folder

```
module-19-scheduling/
├── README.md                            ← you are here
├── kind-configs/
│   └── kind-scheduling.yaml             ← 1 control plane + 3 workers
├── manifests/
│   ├── 00-namespace.yaml                ← namespace "day19"
│   ├── 01-node-affinity-required.yaml   ← only nodes with disktype=ssd
│   ├── 02-node-affinity-preferred.yaml  ← "I'd like zone-b, but anywhere is OK"
│   ├── 03-pod-anti-affinity.yaml        ← one web Pod per node
│   ├── 04-pod-affinity.yaml             ← each cache next to a web Pod
│   ├── 05-gpu-job.yaml                  ← toleration + affinity: the GPU-node pattern
│   ├── 06-noexecute.yaml                ← Pods evicted by a NoExecute taint
│   ├── 07-topology-spread.yaml          ← evenly across zones and nodes
│   └── 08-priorityclasses.yaml          ← low and high priority
├── broken/                              ← 4 scheduling mysteries (section 11)
│   ├── 01-affinity-case.yaml
│   ├── 02-wrong-toleration.yaml
│   ├── 03-toleration-not-attraction.yaml
│   └── 04-spread-missing-label.yaml
└── scripts/
    ├── setup-nodes.sh                   ← give workers zones and disk types
    ├── where-are-my-pods.sh             ← Pod → node → zone, plus a count per node
    ├── priority-demo.sh                 ← watch a high-priority Pod preempt low ones
    └── cleanup-nodes.sh                 ← remove all labels and taints the labs added
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-19-scheduling`

---

## 1. The Problem: "Some Node" Isn't Good Enough

Real requirements sound like this:

| Requirement | Tool |
|---|---|
| "The database must run on SSD nodes" | Node affinity |
| "Never put two payment replicas on the same machine" | Pod anti-affinity |
| "Run the cache on the same node as the web server" | Pod affinity |
| "Nobody uses the expensive GPU nodes except ML jobs" | Taints + tolerations |
| "Spread checkout evenly across zones, so one zone outage can't take it down" | Topology spread |
| "When the cluster is full, payments wins over the nightly report" | PriorityClass + preemption |

Without these, the scheduler only checks "does it fit?" and picks the best-scoring node, which may put all 3 replicas on one machine. One reboot, total outage.

---

## 2. How the Scheduler Decides: Filter, Score, Bind

`kube-scheduler` (Day 3, component 03) watches for Pods with no node assigned and, for each one:

```
               all nodes
                   │
   ① FILTER   ─────┼──── remove nodes that CAN'T run the Pod
                   │       • not enough CPU/memory requests (Day 18)
                   │       • nodeSelector / required node affinity doesn't match
                   │       • a taint the Pod doesn't tolerate
                   │       • required pod (anti-)affinity or DoNotSchedule spread violated
                   │       • volume in another zone/node (Day 16)
                   ▼
            feasible nodes            (none? → Pod stays Pending, with an event saying why)
                   │
   ② SCORE    ─────┼──── rank them: preferred affinity, spreading, balanced resource use...
                   ▼
              best node
                   │
   ③ BIND     ─────┴──── write spec.nodeName → the kubelet on that node starts the Pod
```

The `FailedScheduling` event lists exactly which filters removed which nodes. Learn to read it ([section 12](#12-debugging-a-pending-pod)).

### 🎓 Think of college hostel room allotment

| Hostel allotment | Scheduler |
|---|---|
| Rules: "1st-years only in Block A", "ground floor for medical needs" | **Filter** (required rules) |
| Preferences: "near the library if possible" | **Score** (preferred rules) |
| "Don't put two cricket-team captains in one room" | Pod **anti**-affinity |
| "Put roommates who asked together in the same wing" | Pod **affinity** |
| "Staff quarters: no students" sign on a block | A **taint** |
| A staff pass that lets you in | A **toleration** |
| "Spread each branch evenly across blocks" | **Topology spread** |
| A topper's scholarship guarantee bumps a late applicant | **Priority and preemption** |

---

## 3. The Toolbox at a Glance

| Tool | Set on | Says | Hard or soft |
|---|---|---|---|
| `nodeName` | Pod | "Run **exactly** on this node" (skips the scheduler) | Hard. Avoid it |
| `nodeSelector` | Pod | "Only nodes with these labels" | Hard |
| Node affinity | Pod | Same, with operators and OR/AND logic | Both |
| Pod affinity | Pod | "Near Pods with these labels" | Both |
| Pod anti-affinity | Pod | "Away from Pods with these labels" | Both |
| **Taint** | **Node** | "Keep off, unless you tolerate me" | Hard (`NoSchedule`) or soft (`PreferNoSchedule`) |
| Toleration | Pod | "I'm **allowed** on nodes with that taint" | (permission only) |
| Topology spread | Pod | "Spread my replicas evenly across zones/nodes" | Both |
| PriorityClass | Pod | "I'm more important than those" | Preemption |

> 🔑 The big mental model: **affinity is the Pod choosing nodes; taints are nodes refusing Pods.**

---

## 4. nodeSelector and Node Affinity

You used `nodeSelector` on Day 11:

```yaml
nodeSelector:
  disktype: ssd
```

**Node affinity** does the same job with more power:

```yaml
affinity:
  nodeAffinity:
    requiredDuringSchedulingIgnoredDuringExecution:   # hard: filter
      nodeSelectorTerms:
        - matchExpressions:
            - key: disktype
              operator: In
              values: ["ssd", "nvme"]          # OR between values
            - key: topology.kubernetes.io/zone
              operator: NotIn
              values: ["zone-c"]               # AND between expressions
    preferredDuringSchedulingIgnoredDuringExecution:  # soft: score
      - weight: 80
        preference:
          matchExpressions:
            - key: topology.kubernetes.io/zone
              operator: In
              values: ["zone-b"]
```

| Operator | Meaning |
|---|---|
| `In` / `NotIn` | Label value is (not) in the list |
| `Exists` / `DoesNotExist` | The label key is (not) there |
| `Gt` / `Lt` | Value is greater/less than a number (e.g. `cpu-generation Gt 3`) |

Logic: several **`nodeSelectorTerms` are ORed**; the **expressions inside one term are ANDed**.

### Well-known node labels

| Label | Example | Set by |
|---|---|---|
| `kubernetes.io/hostname` | `techudaan-sched-worker2` | Kubernetes |
| `kubernetes.io/os`, `kubernetes.io/arch` | `linux`, `amd64` / `arm64` | Kubernetes |
| `topology.kubernetes.io/zone` | `ap-south-1a` | The cloud (we fake it in kind) |
| `topology.kubernetes.io/region` | `ap-south-1` | The cloud |
| `node.kubernetes.io/instance-type` | `m6i.large` | The cloud |

---

## 5. Pod Affinity and Anti-Affinity

These look at **other Pods**, not node labels:

```yaml
affinity:
  podAntiAffinity:
    requiredDuringSchedulingIgnoredDuringExecution:
      - labelSelector:
          matchLabels: { app: web }              # Pods like this one...
        topologyKey: kubernetes.io/hostname      # ...not on the same NODE
```

The **`topologyKey`** defines what "same place" means:

| topologyKey | "Same place" = |
|---|---|
| `kubernetes.io/hostname` | the same node |
| `topology.kubernetes.io/zone` | the same zone (data center) |
| `topology.kubernetes.io/region` | the same region |

| Use | Rule |
|---|---|
| High availability: replicas on different nodes | **Anti**-affinity on itself, `hostname` |
| Low latency: cache next to the app | **Affinity** to the app, `hostname` |
| Data residency: everything in one zone | Affinity, `zone` |

> ⚠️ **Required** anti-affinity with more replicas than nodes leaves Pods **Pending** ([Lab 4](#lab-4-pod-anti-affinity-and-affinity)). For most apps, **preferred** anti-affinity or a **topology spread** is safer.

> 💡 Pod affinity is expensive for the scheduler in big clusters (it checks every Pod). Topology spread is usually the better tool for spreading.

---

## 6. Taints and Tolerations

Affinity is a Pod **choosing**. A taint is a node **refusing**:

```bash
kubectl taint node worker3 gpu=true:NoSchedule
```

```yaml
# on the Pod: "I'm allowed on that node"
tolerations:
  - key: gpu
    operator: Equal       # or Exists (any value)
    value: "true"
    effect: NoSchedule
```

| Effect | New Pods without a toleration | Pods already running there |
|---|---|---|
| `PreferNoSchedule` | Avoided if possible | Stay |
| `NoSchedule` | **Never** scheduled there | **Stay** |
| `NoExecute` | Never scheduled there | **Evicted** (immediately, or after `tolerationSeconds`) |

### ⚠️ A toleration is permission, not attraction

```
Taint on the GPU node + toleration on the Pod   = the Pod MAY go there   (or anywhere else!)
+ node affinity / nodeSelector for the GPU node = the Pod WILL go there  ✅
```

The classic **dedicated nodes** pattern needs **both** ([Lab 5](#lab-5-taints-and-tolerations-the-gpu-node), [Broken #3](#11-break-and-fix)).

### Taints you've already met

| Taint | Where | Why |
|---|---|---|
| `node-role.kubernetes.io/control-plane:NoSchedule` | Control-plane nodes | Keep apps off the brain of the cluster |
| `node.kubernetes.io/unschedulable:NoSchedule` | Cordoned nodes (Day 5) | `kubectl cordon` adds it |
| `node.kubernetes.io/not-ready:NoExecute` | A node that stops reporting | Its Pods are evicted after ~5 minutes (a default toleration of 300s) |
| `node.kubernetes.io/memory-pressure`, `disk-pressure` | Struggling nodes | Stop sending more work |

> 💡 DaemonSets (like kube-proxy and the CNI) tolerate almost everything: they must run on every node.

---

## 7. Topology Spread Constraints

The modern way to spread replicas:

```yaml
topologySpreadConstraints:
  - maxSkew: 1                                   # max difference between busiest and emptiest
    topologyKey: topology.kubernetes.io/zone     # spread across zones
    whenUnsatisfiable: DoNotSchedule             # hard (or ScheduleAnyway = soft)
    labelSelector:
      matchLabels: { app: checkout }             # count these Pods
```

```
6 checkout replicas, zones: zone-a (2 nodes), zone-b (1 node)

Without spreading:  zone-a ▓▓▓▓▓  zone-b ▓        (one zone outage = 5/6 gone)
maxSkew: 1:         zone-a ▓▓▓    zone-b ▓▓▓      ✅ (difference ≤ 1)
```

| Field | Meaning |
|---|---|
| `maxSkew` | How uneven it may get. 1 = as even as possible |
| `topologyKey` | The node label that defines groups (zone, node, rack…) |
| `whenUnsatisfiable` | `DoNotSchedule` (filter: may leave Pods Pending) or `ScheduleAnyway` (score) |
| `labelSelector` | Which Pods to count. Usually the Deployment's own labels |

> ⚠️ With `DoNotSchedule`, nodes **missing** the `topologyKey` label can't be used at all ([Broken #4](#11-break-and-fix)).

---

## 8. Priority and Preemption

```yaml
apiVersion: scheduling.k8s.io/v1
kind: PriorityClass
metadata: { name: techudaan-high }
value: 100000                    # bigger = more important
---
# in the Pod
spec:
  priorityClassName: techudaan-high
```

When a high-priority Pod can't fit anywhere, the scheduler may **preempt** (evict) lower-priority Pods to make room:

```
Node full: [batch-low] [batch-low]
checkout (high) arrives → doesn't fit
→ scheduler evicts one batch-low → checkout runs there ✅
→ the evicted batch-low Pod is recreated by its Deployment and waits (Pending)
```

| Fact | Detail |
|---|---|
| Built-in classes | `system-cluster-critical`, `system-node-critical` for core add-ons. Don't use them for apps |
| No class | Priority 0 (unless a class is marked `globalDefault: true`) |
| `preemptionPolicy: Never` | Gets priority in the queue, but never evicts others |
| QoS vs priority | QoS (Day 18) decides **eviction under node pressure**; priority decides **scheduling order and preemption** |

> ⚠️ Preemption is powerful: a misconfigured "high" class on a batch job can evict your production Pods. Keep the list of classes short and controlled.

---

## 9. Required vs Preferred: Hard vs Soft

The long field names are honest:

| Name part | Meaning |
|---|---|
| `requiredDuringScheduling` | **Must** match, or the Pod stays Pending |
| `preferredDuringScheduling` | **Try** to match (scored by `weight`), otherwise schedule anyway |
| `IgnoredDuringExecution` | If labels change **after** the Pod is running, it **stays put** |

> 💡 Nothing moves running Pods to a "better" node later. Pods stay where they were placed until they're deleted or evicted. (The separate **descheduler** project can rebalance them, if you need that.)

---

## 10. Hands-on Labs

### Before you start

```bash
kind create cluster --name techudaan-sched --config kind-configs/kind-scheduling.yaml
bash scripts/setup-nodes.sh
kubectl apply -f manifests/00-namespace.yaml
kubectl config set-context --current --namespace=day19   # so you can skip -n day19
```

✅ **Expected:** 3 workers, each with a zone and a disk type:

```
NAME                       ZONE     DISKTYPE
techudaan-sched-worker     zone-a   ssd
techudaan-sched-worker2    zone-a   hdd
techudaan-sched-worker3    zone-b   ssd
```

> 💡 Labs build on each other. Lab 5 taints worker 3; `scripts/cleanup-nodes.sh` undoes everything at the end.

---

### Lab 1: Watch the scheduler decide

```bash
kubectl create deployment plain --image=registry.k8s.io/pause:3.10 --replicas=6
bash scripts/where-are-my-pods.sh app=plain
kubectl get events --field-selector reason=Scheduled | tail -6
```

✅ **Expected:** 6 Pods spread over the 3 workers (the scheduler's default scoring spreads them), **none** on the control plane. `Scheduled` events show the decision: `Successfully assigned day19/plain-... to techudaan-sched-worker2`.

Why not the control plane?

```bash
kubectl describe node techudaan-sched-control-plane | grep -i taint
```

✅ **Expected:** `node-role.kubernetes.io/control-plane:NoSchedule`. A taint (section 6).

```bash
kubectl delete deployment plain
```

---

### Lab 2: nodeName skips the scheduler

```bash
kubectl run pinned --image=registry.k8s.io/pause:3.10 --overrides='{"spec":{"nodeName":"techudaan-sched-control-plane"}}'
kubectl get pod pinned -o wide
```

✅ **Expected:** it runs **on the control plane**, despite the taint. `nodeName` bypasses the scheduler and its checks, which is exactly why you shouldn't use it in real workloads.

```bash
kubectl delete pod pinned
```

---

### Lab 3: Node affinity, required and preferred

```bash
kubectl apply -f manifests/01-node-affinity-required.yaml
kubectl rollout status deployment/ssd-db
bash scripts/where-are-my-pods.sh app=ssd-db
```

✅ **Expected:** 4 Pods, only on `worker` and `worker3` (the `ssd` nodes). Never on `worker2` (hdd).

```bash
kubectl apply -f manifests/02-node-affinity-preferred.yaml
kubectl rollout status deployment/likes-zone-b
bash scripts/where-are-my-pods.sh app=likes-zone-b
```

✅ **Expected:** most (often all) of the 6 Pods on `worker3` (zone-b), maybe a few elsewhere. A **preference** is a strong nudge in the scoring, not a rule; other scores (like spreading) still count.

---

### Lab 4: Pod anti-affinity and affinity

```bash
kubectl apply -f manifests/03-pod-anti-affinity.yaml
kubectl rollout status deployment/web
bash scripts/where-are-my-pods.sh app=web
```

✅ **Expected:** exactly **one web Pod per worker**.

Scale beyond the number of workers:

```bash
kubectl scale deployment web --replicas=4
sleep 5
bash scripts/where-are-my-pods.sh app=web
kubectl describe pod -l app=web | grep -A3 "FailedScheduling" | head -4
```

✅ **Expected:** the 4th Pod is **Pending**: `didn't match pod anti-affinity rules`. A **required** rule can't be bent. Scale back:

```bash
kubectl scale deployment web --replicas=3
```

Now put a cache next to each web Pod:

```bash
kubectl apply -f manifests/04-pod-affinity.yaml
kubectl rollout status deployment/cache
bash scripts/where-are-my-pods.sh 'app in (web,cache)'
```

✅ **Expected:** every node has exactly one `web` and one `cache`. They found each other through labels.

---

### Lab 5: Taints and tolerations, the GPU node

Turn worker 3 into a dedicated "GPU node":

```bash
GPU=techudaan-sched-worker3
kubectl label node $GPU gpu=true
kubectl taint node $GPU gpu=true:NoSchedule
kubectl describe node $GPU | grep Taints
bash scripts/where-are-my-pods.sh 'app in (web,cache,ssd-db)'
```

✅ **Expected:** the Pods already on worker 3 are **still there**. `NoSchedule` only affects **new** Pods.

Ordinary new Pods now avoid it:

```bash
kubectl create deployment ordinary --image=registry.k8s.io/pause:3.10 --replicas=6
bash scripts/where-are-my-pods.sh app=ordinary
```

✅ **Expected:** all 6 on `worker` and `worker2`. **None** on worker 3.

The ML job has a toleration **and** affinity:

```bash
kubectl apply -f manifests/05-gpu-job.yaml
kubectl rollout status deployment/ml-training
bash scripts/where-are-my-pods.sh app=ml-training
```

✅ **Expected:** both Pods on **worker 3**. Read `05-gpu-job.yaml` and notice the two parts: the toleration lets them in, the affinity pulls them there.

```bash
kubectl delete deployment ordinary
```

---

### Lab 6: NoExecute evicts running Pods

Pick a node for maintenance (worker 2), pin 3 test Pods there, then taint it:

```bash
MNT=techudaan-sched-worker2
kubectl label node $MNT techudaan/maintenance-target=yes
kubectl apply -f manifests/06-noexecute.yaml
kubectl wait --for=condition=Ready pod/stays-30s pod/stays-ever pod/no-toleration --timeout=60s
kubectl taint node $MNT maintenance=true:NoExecute
kubectl get pods stays-30s stays-ever no-toleration -w
```

✅ **Expected** (press `Ctrl+C` after ~40 seconds):

- `no-toleration`: terminated **immediately**
- `stays-30s`: terminated after about **30 seconds**
- `stays-ever`: keeps running

Other Pods on worker 2 (from earlier labs) are evicted too, and their Deployments recreate them on another node. That's how node maintenance works.

🤔 **Look closely:** `bash scripts/where-are-my-pods.sh 'app in (web,cache)'`. The replacement `web` Pod may be **Pending**. Why? Its required anti-affinity allows only one `web` per node, worker 2 is now tainted, and worker 3 still has the GPU taint from Lab 5. Every rule you add shrinks the list of possible nodes.

```bash
kubectl taint node $MNT maintenance-
kubectl delete pod stays-ever --ignore-not-found
```

> 💡 `kubectl drain` (Day 5) does something similar but more politely: it cordons the node and evicts Pods while respecting PodDisruptionBudgets.

---

### Lab 7: Topology spread across zones

Clear the GPU taint first so all 3 workers are usable:

```bash
kubectl taint node techudaan-sched-worker3 gpu-
kubectl apply -f manifests/07-topology-spread.yaml
kubectl rollout status deployment/checkout
bash scripts/where-are-my-pods.sh app=checkout
```

✅ **Expected:** **3 Pods in zone-a and 3 in zone-b**, even though zone-a has 2 nodes and zone-b only 1. The zone constraint is hard (`DoNotSchedule`); the per-node one is soft, so zone-a's 3 are split 2+1 across its nodes.

```bash
kubectl scale deployment checkout --replicas=7
sleep 3; bash scripts/where-are-my-pods.sh app=checkout
```

✅ **Expected:** 4 + 3. Still within `maxSkew: 1`.

---

### Lab 8: Priority and preemption

```bash
bash scripts/priority-demo.sh
```

The script:

1. creates `techudaan-low` and `techudaan-high` PriorityClasses
2. fills one worker with 2 **low-priority** Pods, each requesting ~40% of its memory
3. waits for you to press Enter, then starts a **high-priority** Pod that needs ~40% on the same node

✅ **Expected:** `checkout-critical` ends up **Running**; one `batch-low` Pod is **evicted** and its replacement waits in `Pending`. Events mention **Preempted**.

```bash
kubectl get priorityclass
kubectl get pods -o custom-columns=POD:.metadata.name,PRIORITY:.spec.priority,STATUS:.status.phase
```

---

### Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace day19
bash scripts/cleanup-nodes.sh
kind delete cluster --name techudaan-sched       # when you're done
```

---

## 11. Break and Fix

Setup (fresh namespace, labelled workers):

```bash
kubectl apply -f manifests/00-namespace.yaml && bash scripts/setup-nodes.sh
```

| # | File | Setup | Symptom |
|---|---|---|---|
| 1 | `01-affinity-case.yaml` | none | Both Pods Pending, though 2 nodes have SSDs |
| 2 | `02-wrong-toleration.yaml` | Lab 5's taint and label on worker 3 | Pending: `untolerated taint {gpu: true}`, despite a gpu toleration |
| 3 | `03-toleration-not-attraction.yaml` | Lab 5's taint on worker 3 | No error, but Pods scatter instead of running on the GPU node |
| 4 | `04-spread-missing-label.yaml` | none | All Pods Pending: `didn't match pod topology spread constraints` |

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 Case-sensitive values.** The rule asks for `disktype In ["SSD"]`; the nodes say `ssd`. Label values are **case-sensitive**. `kubectl get nodes -L disktype` shows the truth. Fix the value to `ssd`.

**#2 Toleration value doesn't match.** The taint is `gpu=true:NoSchedule`; the toleration says `value: "yes"`. With `operator: Equal`, key, value **and** effect must all match. Fix: `value: "true"`, or use `operator: Exists` (any value) and drop the `value` line.

**#3 Toleration ≠ attraction.** The toleration only **allows** the Pods onto the GPU node; nothing **pulls** them there, so they land wherever scoring sends them. Add node affinity (or `nodeSelector: {gpu: "true"}`) like `manifests/05-gpu-job.yaml`. Dedicated nodes need **taint + toleration + affinity**.

**#4 Spread on a label nobody has.** `topology.kubernetes.io/region` isn't on any node in this kind cluster. With `DoNotSchedule`, nodes without the key are excluded, so no node is left. Spread on a label your nodes actually have (`topology.kubernetes.io/zone` or `kubernetes.io/hostname`), or use `ScheduleAnyway`. On a real cloud, nodes get `region` automatically.

</details>

---

## 12. Debugging a Pending Pod

```bash
kubectl describe pod <name> | grep -A10 Events
```

A typical message, and how to read it:

```
0/4 nodes are available:
  1 node(s) had untolerated taint {node-role.kubernetes.io/control-plane: },   ← taint
  1 node(s) didn't match Pod's node affinity/selector,                          ← affinity / nodeSelector
  2 node(s) didn't match pod anti-affinity rules.                               ← anti-affinity
  preemption: 0/4 nodes are available: ...
```

| Message contains | Look at |
|---|---|
| `Insufficient cpu` / `memory` | Requests vs node allocatable (Day 18) |
| `didn't match Pod's node affinity/selector` | `nodeSelector`, node affinity; `kubectl get nodes --show-labels` |
| `untolerated taint` | `kubectl describe node \| grep Taints` vs the Pod's tolerations |
| `didn't match pod affinity rules` / `anti-affinity rules` | Labels of the other Pods, `topologyKey`, replica count vs nodes |
| `didn't match pod topology spread constraints` | `maxSkew`, `topologyKey` label present on nodes? |
| `volume node affinity conflict` | The PV lives on another node/zone (Day 16) |
| `node(s) were unschedulable` | Cordoned nodes (Day 5): `kubectl uncordon` |

---

## 13. Commands Cheat Sheet

| Task | Command |
|---|---|
| Where did Pods land? | `kubectl get pods -o wide` |
| Node labels as columns | `kubectl get nodes -L topology.kubernetes.io/zone,disktype` |
| Label a node | `kubectl label node <n> disktype=ssd` (remove: `disktype-`) |
| Taint a node | `kubectl taint node <n> gpu=true:NoSchedule` |
| Remove a taint | `kubectl taint node <n> gpu-` |
| See taints | `kubectl describe node <n> \| grep Taints` |
| Why Pending? | `kubectl describe pod <p>` → Events |
| Scheduling events | `kubectl get events --field-selector reason=FailedScheduling` |
| Cordon / uncordon | `kubectl cordon <n>` · `kubectl uncordon <n>` |
| Priority classes | `kubectl get priorityclass` |
| Field docs | `kubectl explain pod.spec.affinity` · `pod.spec.tolerations` · `pod.spec.topologySpreadConstraints` |

---

## 14. Quiz and Interview Questions

### Self-check quiz

1. What are the scheduler's three steps?
2. What's the difference between `nodeSelector` and node affinity?
3. What does `topologyKey: kubernetes.io/hostname` mean in pod anti-affinity?
4. A node has `gpu=true:NoSchedule`. A Pod has a matching toleration and nothing else. Will it run on the GPU node?
5. What's the difference between `NoSchedule` and `NoExecute`?
6. 6 replicas, topology spread on zone with `maxSkew: 1`, zones a and b. How are they spread?
7. What does `IgnoredDuringExecution` mean?
8. What happens when a high-priority Pod can't fit anywhere?

<details>
<summary>Answers</summary>

1. Filter (remove nodes that can't run it), score (rank the rest), bind (assign the best node).
2. Both select nodes by label. Node affinity adds operators (`In`, `NotIn`, `Exists`, `Gt`…), OR/AND logic and soft preferences.
3. "The same place" means the same node: replicas must not share a node.
4. Maybe. A toleration only allows it; it needs node affinity or a nodeSelector to be sent there.
5. `NoSchedule` blocks new Pods; `NoExecute` also evicts running Pods that don't tolerate it.
6. 3 and 3.
7. If node or Pod labels change after scheduling, the running Pod isn't moved.
8. The scheduler may preempt (evict) lower-priority Pods to make room.

</details>

### 🎤 Interview questions

- Walk me through how kube-scheduler picks a node for a Pod.
- How would you make sure 3 replicas never run on the same node? Across zones?
- Explain taints and tolerations. How do you build dedicated nodes for one team or for GPUs?
- Node affinity vs taints: when do you use which?
- What's the difference between pod anti-affinity and topology spread constraints? Which would you choose?
- What are PriorityClasses and preemption? What can go wrong?
- A Pod is Pending. How do you find out why?

---

➡️ **Next:** Day 20: StatefulSets: stable names and one disk per replica, for databases and other stateful apps.
