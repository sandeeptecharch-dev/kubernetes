# Day 18: Requests, Limits and QoS ⚖️

> One Pod with a memory leak eats the whole node, and 30 other Pods die with it. Another Pod lands on a node that's already full and runs at half speed. Both happen when containers don't say **how much CPU and memory they need**. Today you learn **requests** (what the scheduler reserves), **limits** (the hard ceiling), what really happens when a Pod crosses them (throttling vs **OOMKilled**), and the **QoS classes** that decide who gets evicted first.

⏱️ **Time:** about 2 hours · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** intermediate

🏠 [Course home](../README.md) · ⬅️ [Day 17: StorageClasses](../module-17-storageclasses/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: noisy neighbours](#1-the-problem-noisy-neighbours)
2. [Units: millicores and mebibytes](#2-units-millicores-and-mebibytes)
3. [Requests: what the scheduler reserves](#3-requests-what-the-scheduler-reserves)
4. [Limits: the hard ceiling](#4-limits-the-hard-ceiling)
5. [CPU vs memory: throttled vs killed](#5-cpu-vs-memory-throttled-vs-killed)
6. [QoS classes: who gets evicted first](#6-qos-classes-who-gets-evicted-first)
7. [Node capacity vs allocatable](#7-node-capacity-vs-allocatable)
8. [LimitRange and ResourceQuota](#8-limitrange-and-resourcequota)
9. [How to choose good numbers](#9-how-to-choose-good-numbers)
10. [Hands-on labs](#10-hands-on-labs)
11. [Break and fix](#11-break-and-fix)
12. [Debugging checklist](#12-debugging-checklist)
13. [Commands cheat sheet](#13-commands-cheat-sheet)
14. [Quiz and interview questions](#14-quiz-and-interview-questions)

---

## Files in This Folder

```
module-18-requests-limits-qos/
├── README.md                       ← you are here
├── manifests/
│   ├── 00-namespace.yaml           ← namespace "day18"
│   ├── 01-too-big-pod.yaml         ← asks for more than any node has → Pending
│   ├── 02-cpu-burner.yaml          ← busy loops: with and without a CPU limit
│   ├── 03-memory-hog.yaml          ← tries to use 150Mi with a 100Mi limit → OOMKilled
│   ├── 04-qos-classes.yaml         ← Guaranteed, Burstable, BestEffort side by side
│   ├── 05-limitrange.yaml          ← namespace defaults for Pods that forget resources
│   └── 06-resourcequota.yaml       ← a total budget for the namespace
├── broken/                         ← 4 resource mistakes (section 11)
│   ├── 01-unit-mixup.yaml
│   ├── 02-request-above-limit.yaml
│   ├── 03-gi-vs-mi.yaml
│   └── 04-quota-needs-requests.yaml
└── scripts/
    ├── install-metrics-server.sh   ← makes "kubectl top" work on kind
    ├── qos-table.sh                ← Pods with QoS class, requests and limits
    └── node-budget.sh              ← per node: capacity, allocatable, already requested
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-18-requests-limits-qos`

---

## 1. The Problem: Noisy Neighbours

A node is shared by many Pods. Without resource settings:

```
Node: 4 CPU, 8 GiB
├── api          (normally 300 MiB)
├── frontend     (normally 200 MiB)
├── reports      ← memory leak: 300 MiB → 2 GiB → 6 GiB → 7.9 GiB 📈
└── payments     (normally 500 MiB)

7.9 GiB used → the node runs out of memory → the kernel and kubelet start killing things
→ payments dies too, even though it did nothing wrong 😱
```

And on the scheduling side:

```
Scheduler: "This node has 0 Pods requesting anything... looks empty!"
→ puts 40 Pods on one node → everything runs slowly
```

Kubernetes needs two numbers from you, for each container:

| Setting | Question it answers | Used by |
|---|---|---|
| **request** | "How much do I need to run normally?" | The **scheduler** (where can this Pod fit?) and fair sharing |
| **limit** | "What's the most I'm ever allowed to use?" | The **kubelet and Linux kernel** (enforced at runtime) |

### 🚆 Think of an Indian Railways reservation

| Railways | Kubernetes |
|---|---|
| Your **reserved seat** (berth 42): yours, guaranteed | **Request**: always available for you |
| You may stretch into an empty berth if nobody's there | Using more than the request, if the node has spare capacity |
| The TTE: "you can't take more than 2 berths" | **Limit** |
| Booking checks the coach has seats before confirming | The **scheduler** checks requests fit on the node |
| Confirmed ticket / RAC / waiting list | **Guaranteed / Burstable / BestEffort** QoS |
| Overbooked train: waiting list goes first | Under pressure, BestEffort Pods are evicted first |

---

## 2. Units: Millicores and Mebibytes

### CPU

| You write | Means |
|---|---|
| `1` | 1 whole CPU (1 vCPU / core / hyperthread) |
| `500m` | 500 **millicores** = 0.5 CPU |
| `100m` | 0.1 CPU, the smallest common setting |
| `0.25` | same as `250m` |

### Memory

| You write | Means | Notes |
|---|---|---|
| `128Mi` | 128 **mebibytes** = 128 × 1024 × 1024 bytes | ✅ Use the `Ki`, `Mi`, `Gi` (powers of 1024) style |
| `128M` | 128 **megabytes** = 128 × 1000 × 1000 bytes | Works, ~5% smaller than `128Mi` |
| `1Gi` | 1024 Mi | |
| `128m` | 0.128 **bytes** 😱 | ⚠️ lowercase `m` means **milli**. Almost certainly a bug ([Broken #1](#11-break-and-fix)) |

---

## 3. Requests: What the Scheduler Reserves

```yaml
resources:
  requests:
    cpu: 250m
    memory: 128Mi
```

The scheduler places a Pod only on a node where:

```
sum of requests of Pods already on the node + this Pod's requests ≤ node allocatable
```

| Fact | Detail |
|---|---|
| Based on **requests**, not real usage | A node full of idle Pods with big requests is "full" to the scheduler |
| No node fits → **Pending** | Event: `0/3 nodes are available: 3 Insufficient cpu` ([Lab 3](#lab-3-a-pod-too-big-for-any-node)) |
| Requests also mean **fair sharing** | When CPU is busy, each container gets CPU time in proportion to its CPU request |
| Requests are **not** a cap | A container can use more than it requests, if the node has spare capacity and the limit allows |

---

## 4. Limits: the Hard Ceiling

```yaml
resources:
  requests:
    cpu: 250m
    memory: 128Mi
  limits:
    cpu: 500m
    memory: 256Mi
```

| Rule | Detail |
|---|---|
| Limit ≥ request | A request above its limit is rejected ([Broken #2](#11-break-and-fix)) |
| Limit but no request | The request is set **equal to the limit** automatically |
| No limit | The container may use whatever the node has free (risky for memory) |
| Enforced by | The Linux kernel (**cgroups**), set up by the kubelet and container runtime |

---

## 5. CPU vs Memory: Throttled vs Killed

The most important table today:

| | CPU | Memory |
|---|---|---|
| Can it be taken back? | Yes: CPU time is **compressible** | No: memory is **incompressible** |
| Using more than the **limit** | **Throttled**: slowed down, never killed | **OOMKilled**: the container is killed (exit code **137**) and restarted |
| What you see | Slow responses, high latency, `nr_throttled` growing | `Last State: Terminated, Reason: OOMKilled`, restarts, `CrashLoopBackOff` |
| Node runs short | Everyone slows down in proportion to requests | The kubelet **evicts** Pods (by QoS, next section) |

```
CPU limit hit:     🐢 "slow down"   (Lab 4)
Memory limit hit:  💀 "you're dead"  (Lab 5)
```

> 💡 **The CPU limits debate.** Many experienced teams set CPU **requests** on everything but **no CPU limits** (or generous ones) for latency-sensitive apps, because throttling can add delays even when the node has idle CPU. Others keep CPU limits for predictability and fairness, especially in multi-tenant clusters. **Memory limits are a different story: almost everyone sets them.** Know both views; follow your team's standard.

---

## 6. QoS Classes: Who Gets Evicted First

Kubernetes puts every Pod in one of three **Quality of Service** classes, automatically, from its requests and limits:

| QoS class | Rule | Railway ticket | Evicted |
|---|---|---|---|
| **Guaranteed** | **Every** container has CPU **and** memory requests **equal** to limits | Confirmed berth | **Last** |
| **Burstable** | At least one container has a request or limit, but not Guaranteed | RAC | Middle (those using most above their request go first) |
| **BestEffort** | **No** requests or limits on any container | Waiting list | **First** |

```bash
kubectl get pod <name> -o jsonpath='{.status.qosClass}'
```

When a node runs low on memory, the kubelet **evicts** Pods to protect the node: BestEffort first, then Burstable Pods using the most above their requests, Guaranteed last. If memory runs out too fast, the kernel's OOM killer also prefers the same order.

| Workload | Sensible QoS |
|---|---|
| Databases, payment services, anything critical | **Guaranteed** |
| Most web apps and APIs | **Burstable** (requests set, memory limit set) |
| Throwaway batch jobs, experiments | BestEffort is OK, but rarely a good idea |

> 💡 QoS is about **eviction under pressure**. To keep a critical Pod scheduled **ahead** of others when the cluster is full, there's also **PriorityClass** (a later topic).

---

## 7. Node Capacity vs Allocatable

```
capacity     = everything the machine has
allocatable  = capacity − reserved for the OS and Kubernetes (kubelet, container runtime) − eviction buffer
```

The scheduler only hands out **allocatable**:

```bash
kubectl describe node <node> | grep -A6 "Allocatable"
kubectl describe node <node> | grep -A8 "Allocated resources"
```

```
Allocated resources:
  Resource           Requests     Limits
  cpu                950m (11%)   2 (25%)
  memory             490Mi (6%)   1Gi (13%)
```

> 💡 **Limits can add up to more than 100%** of a node (overcommit). **Requests can't.** That's normal, and it's why memory limits and QoS matter.

> 🖥️ On kind, every node is a container on your laptop, so each node reports your **laptop's** full CPU and memory. Real clusters have separate machines.

---

## 8. LimitRange and ResourceQuota

You saw these briefly on Day 5. They're how a platform team enforces good habits per namespace:

| Object | Scope | Does |
|---|---|---|
| **LimitRange** | Each **container** (or Pod) in a namespace | Fills in **default** requests/limits for containers that don't set them; enforces **min/max** per container |
| **ResourceQuota** | The **whole namespace** | Caps the **total**: e.g. all Pods together may request ≤ 4 CPU and 8Gi, at most 50 Pods |

They work as a pair:

```
ResourceQuota on requests.cpu exists
  └── a Pod without a CPU request is REJECTED ("must specify requests.cpu")
        └── unless a LimitRange fills in a default for it ✅
```

> 💡 That rejection doesn't show on the Deployment. The **ReplicaSet** can't create Pods, so look at its events ([Broken #4](#11-break-and-fix)). Remember Day 8!

---

## 9. How to Choose Good Numbers

Guessing is normal at first. Then measure and adjust:

1. **Start** with a sensible guess: e.g. `cpu: 100m`, `memory: 128Mi` request; `memory: 256Mi` limit
2. **Measure** real usage under real load: `kubectl top pod`, or Prometheus/Grafana over days
3. **Requests** ≈ normal usage (around the typical value, e.g. a high percentile)
4. **Memory limit** = peak usage plus headroom; **equal to the request** for critical apps (Guaranteed)
5. **Watch** for `OOMKilled`, throttling and Pending Pods; adjust
6. **Automate** later: the **Vertical Pod Autoscaler (VPA)** can recommend or set requests; the **HPA** adds replicas (a later topic)

| Mistake | Effect |
|---|---|
| No requests anywhere | Scheduler stacks Pods blindly; BestEffort Pods are evicted first |
| Requests far too high | "Cluster full" while CPUs sit idle; you pay for unused nodes 💸 |
| Memory limit too low | OOMKilled loops |
| Memory limit way above the request on many Pods | Heavy overcommit; node memory pressure and evictions |
| Java/Node.js not told about the limit | The runtime grows past the container limit and is OOMKilled. Modern JVMs read container limits; tune heap settings to fit |

> 🆕 Newer Kubernetes versions can change a running Pod's CPU and memory **in place** (no restart) through the Pod's `resize` subresource. Check your cluster version's docs before relying on it.

---

## 10. Hands-on Labs

### Before you start

```bash
kubectl apply -f manifests/00-namespace.yaml
kubectl config set-context --current --namespace=day18   # so you can skip -n day18
```

---

### Lab 1: How big are your nodes?

```bash
bash scripts/node-budget.sh
```

✅ **Expected:** per node: `capacity`, slightly smaller `allocatable`, and `Allocated resources` already requested by system Pods (CoreDNS, kube-proxy and so on). On kind, every node shows your laptop's CPU count.

---

### Lab 2: Turn on kubectl top

```bash
kubectl top nodes 2>&1 | head -2        # error: Metrics API not available
bash scripts/install-metrics-server.sh
kubectl top nodes
kubectl top pods -A --sort-by=memory | head
```

✅ **Expected:** real CPU (in millicores) and memory usage per node and Pod. **Usage** is live; **requests and limits** are what you declared. Today you'll compare the two.

---

### Lab 3: A Pod too big for any node

```bash
kubectl apply -f manifests/01-too-big-pod.yaml
kubectl get pod too-big
kubectl describe pod too-big | grep -A4 Events
```

✅ **Expected:** `Pending`, with `0/3 nodes are available: ... Insufficient cpu, ... Insufficient memory`. The scheduler compared the **requests** with each node's allocatable, and nothing fits. It will wait forever.

```bash
kubectl delete pod too-big
```

---

### Lab 4: CPU limits throttle

```bash
kubectl apply -f manifests/02-cpu-burner.yaml
sleep 60
kubectl top pods
```

✅ **Expected:**

```
NAME               CPU(cores)   MEMORY(bytes)
burner-limited     200m         ...      ← stuck at its 200m limit
burner-unlimited   1000m        ...      ← a whole CPU (if the node has one free)
```

Both are running; neither was killed. Look at the kernel's throttling counters:

```bash
kubectl exec burner-limited -- cat /sys/fs/cgroup/cpu.stat
kubectl exec burner-unlimited -- cat /sys/fs/cgroup/cpu.stat
```

✅ **Expected:** for `burner-limited`, `nr_throttled` and `throttled_usec` keep growing: the kernel pauses it many times per second. For `burner-unlimited`, they stay at 0.

> 💡 If `cpu.stat` isn't found, your machine uses cgroup v1. The idea is the same; the file paths differ.

```bash
kubectl delete -f manifests/02-cpu-burner.yaml    # stop burning your laptop's CPU 🔥
```

---

### Lab 5: Memory limits kill (OOMKilled)

```bash
kubectl apply -f manifests/03-memory-hog.yaml
sleep 20
kubectl get pod memory-hog
kubectl describe pod memory-hog | grep -A6 "Last State"
```

✅ **Expected:**

```
Last State:   Terminated
  Reason:     OOMKilled
  Exit Code:  137
Restart Count: 2
```

and the status cycling between `OOMKilled` and `CrashLoopBackOff`. The container tried to hold 150Mi with a 100Mi limit, so the kernel killed it.

```bash
kubectl get events --field-selector involvedObject.name=memory-hog | tail -5
kubectl delete pod memory-hog
```

> 🔢 **Exit code 137** = 128 + 9 (SIGKILL). When you see 137 in real life, think "memory limit" first.

---

### Lab 6: QoS classes

```bash
kubectl apply -f manifests/04-qos-classes.yaml
bash scripts/qos-table.sh
```

✅ **Expected:**

| POD | QOS |
|---|---|
| qos-guaranteed | Guaranteed |
| qos-burstable | Burstable |
| qos-besteffort | BestEffort |

🤔 **Try:** copy `qos-guaranteed`, change only its memory **limit** to `65Mi`, and apply it under a new name. Which class does it get now? (Burstable: requests and limits must be exactly equal.)

---

### Lab 7: LimitRange fills in defaults

```bash
kubectl apply -f manifests/05-limitrange.yaml
kubectl describe limitrange container-defaults -n day18-team
kubectl get pod forgetful -n day18-team -o jsonpath='{.spec.containers[0].resources}{"\n"}'
bash scripts/qos-table.sh day18-team
```

✅ **Expected:** `forgetful` had **no** resources in its YAML, but now has `requests: 100m / 64Mi` and `limits: 500m / 256Mi`, filled in by the LimitRange. QoS: **Burstable**.

Now try to break the maximum:

```bash
kubectl run greedy -n day18-team --image=busybox:1.36 --overrides='{"spec":{"containers":[{"name":"greedy","image":"busybox:1.36","command":["sleep","infinity"],"resources":{"limits":{"memory":"2Gi"}}}]}}'
```

✅ **Expected:** rejected: maximum memory usage per container is `512Mi`.

---

### Lab 8: ResourceQuota caps the namespace

```bash
kubectl apply -f manifests/06-resourcequota.yaml
kubectl describe resourcequota team-budget -n day18-team
```

✅ **Expected:** the `Used` column includes `forgetful` and the 2 `api` Pods.

Scale up and hit the budget:

```bash
kubectl scale deployment api -n day18-team --replicas=5
sleep 5
kubectl get deployment api -n day18-team
kubectl describe resourcequota team-budget -n day18-team
```

✅ **Expected:** `READY 3/5`. Do the maths: `forgetful` has a 500m CPU **limit**, each `api` Pod 400m. 500m + 3 × 400m = 1700m fits under `limits.cpu: 2`; a 4th `api` Pod would make it 2100m. So **`limits.cpu`** is hit first, before `requests.cpu`.

Find where Kubernetes reports it:

```bash
kubectl describe rs -n day18-team -l app=api | grep -A3 Events
```

✅ **Expected:** `FailedCreate ... exceeded quota: team-budget, requested: limits.cpu=400m, used: limits.cpu=1700m, limited: limits.cpu=2`.

---

### Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace day18 day18-team day18-strict --ignore-not-found
# keep metrics-server: you'll use kubectl top again. To remove it:
# kubectl delete -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
```

---

## 11. Break and Fix

```bash
kubectl apply -f manifests/00-namespace.yaml
```

| # | File | Symptom |
|---|---|---|
| 1 | `01-unit-mixup.yaml` | Applies fine, but the container never starts |
| 2 | `02-request-above-limit.yaml` | `kubectl apply` fails |
| 3 | `03-gi-vs-mi.yaml` | All 3 Pods `Pending` on an almost empty cluster |
| 4 | `04-quota-needs-requests.yaml` | Deployment `READY 0/2` and **no Pods at all** |

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 `128m` memory.** Lowercase `m` means **milli**: 0.128 bytes. Kubernetes accepts the number, but the container runtime can't start a container with a memory limit that small and reports an error (look in `kubectl describe pod tiny-memory`, Events). Use `128Mi`.

**#2 Request above limit.** CPU request `500m` with a limit of `250m`. Error: the request must be less than or equal to the limit. Fix one of them, e.g. request `250m`, limit `500m`.

**#3 Gi instead of Mi.** Each Pod requests **512Gi** of memory. No node has that, so:

```bash
kubectl describe pod -l app=reports | grep -A3 Events      # Insufficient memory
```

Use `512Mi`. One letter, three stuck Pods.

**#4 Quota without requests.** The namespace has a ResourceQuota on `requests.cpu` and `requests.memory`, so every Pod **must** declare them, and there's no LimitRange to fill them in. The API rejects each Pod, so none exist:

```bash
kubectl describe rs -n day18-strict | grep -A3 Events
# FailedCreate ... failed quota: strict-budget: must specify requests.cpu for: nginx; requests.memory for: nginx
```

Fix: add `resources.requests` to the container (best), or add a LimitRange with `defaultRequest` to the namespace.

</details>

Clean up: `kubectl delete namespace day18 day18-strict --ignore-not-found`

---

## 12. Debugging Checklist

| Symptom | Likely cause | Check |
|---|---|---|
| Pod `Pending`, `Insufficient cpu/memory` | Requests too big, or nodes full of requests | `kubectl describe pod`, `bash scripts/node-budget.sh` |
| `OOMKilled`, exit code 137, restarts | Memory limit too low, or a leak | `kubectl describe pod` → Last State; `kubectl top pod` |
| Slow app, CPU stuck at a round number | CPU throttling at the limit | `kubectl top pod`, `cpu.stat` `nr_throttled` |
| Pods `Evicted` | Node under memory/disk pressure; low QoS Pods go first | `kubectl get pods --field-selector=status.phase=Failed`, `kubectl describe node` (Conditions) |
| Deployment has no Pods | ResourceQuota rejection or LimitRange max | `kubectl describe rs`, `kubectl describe quota` |
| `CreateContainerError` / `RunContainerError` | Impossible values (e.g. `128m` memory) | `kubectl describe pod` |
| `kubectl top` fails | metrics-server not installed or not ready | `kubectl get pods -n kube-system -l k8s-app=metrics-server` |

---

## 13. Commands Cheat Sheet

| Task | Command |
|---|---|
| Live usage | `kubectl top nodes` · `kubectl top pods --sort-by=cpu` |
| Per container | `kubectl top pod <name> --containers` |
| Node budget | `kubectl describe node <name> \| grep -A8 "Allocated resources"` |
| A Pod's QoS | `kubectl get pod <name> -o jsonpath='{.status.qosClass}'` |
| Why was it killed? | `kubectl describe pod <name> \| grep -A6 "Last State"` |
| Set resources quickly | `kubectl set resources deployment <name> --requests=cpu=100m,memory=128Mi --limits=memory=256Mi` |
| LimitRanges / quotas | `kubectl get limitrange,resourcequota` · `kubectl describe quota` |
| Quota rejections | `kubectl describe rs <name>` → Events |
| Field docs | `kubectl explain pod.spec.containers.resources` |

---

## 14. Quiz and Interview Questions

### Self-check quiz

1. What's the difference between a request and a limit? Who uses each?
2. What happens when a container uses more CPU than its limit? More memory than its limit?
3. What does exit code 137 usually mean?
4. A Pod has requests 100m/64Mi and limits 100m/64Mi on its only container. What's its QoS class?
5. Which Pods are evicted first when a node runs low on memory?
6. A Pod is `Pending` with `Insufficient memory`, but `kubectl top nodes` shows plenty of free memory. Why?
7. What does `memory: 128m` mean?
8. A namespace has a ResourceQuota on `requests.cpu`. A Deployment's Pods don't set requests. What happens, and how do you fix it?

<details>
<summary>Answers</summary>

1. A request is the amount reserved for the container (used by the scheduler and for fair CPU sharing); a limit is the maximum it may use (enforced by the kernel at runtime).
2. CPU: it's throttled (slowed down). Memory: it's OOMKilled and restarted.
3. The process was killed with SIGKILL (128 + 9), most often by the OOM killer for exceeding the memory limit.
4. Guaranteed.
5. BestEffort, then Burstable Pods using the most above their requests; Guaranteed last.
6. The scheduler uses **requests**, not real usage. The nodes are fully requested even if the Pods are idle.
7. 0.128 bytes: lowercase `m` is milli. You almost certainly meant `128Mi`.
8. The API rejects the Pods (`must specify requests.cpu`), so the ReplicaSet can't create any. Add requests to the containers, or a LimitRange with defaults.

</details>

### 🎤 Interview questions

- Explain requests and limits. How does the scheduler use them?
- What's the difference between CPU throttling and OOMKill? Why does CPU behave differently from memory?
- What are the QoS classes, and how does Kubernetes decide which Pods to evict?
- Should you set CPU limits? Argue both sides.
- A service is getting `OOMKilled` every few hours. How do you investigate and fix it?
- How would you right-size requests and limits for a new microservice?
- What do LimitRange and ResourceQuota do, and how do they work together?

---

➡️ **Next:** Day 19: StatefulSets: stable names and one disk per replica, for databases and other stateful apps.
