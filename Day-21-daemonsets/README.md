# Day 21: DaemonSets 🛰️

> Some things must run on **every** node: the log collector, the metrics agent, the network plugin, the security scanner. Add a node, and the agent should appear by itself. Remove one, and it should go. That's a **DaemonSet**: "exactly one copy of this Pod per node". You already run several without knowing it. Today you'll find them, build your own log collector and node exporter, limit them to some nodes, and update them safely.

⏱️ **Time:** about 90 minutes · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** intermediate

🏠 [Course home](../README.md) · ⬅️ [Day 20: StatefulSets](../module-20-statefulsets/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: one agent per machine](#1-the-problem-one-agent-per-machine)
2. [What a DaemonSet does](#2-what-a-daemonset-does)
3. [You already run DaemonSets](#3-you-already-run-daemonsets)
4. [Anatomy of a DaemonSet](#4-anatomy-of-a-daemonset)
5. [Which nodes? Taints, tolerations and selectors](#5-which-nodes-taints-tolerations-and-selectors)
6. [Talking to the node: hostPath, hostNetwork, hostPort](#6-talking-to-the-node-hostpath-hostnetwork-hostport)
7. [Updating a DaemonSet](#7-updating-a-daemonset)
8. [Good habits for node agents](#8-good-habits-for-node-agents)
9. [Deployment vs StatefulSet vs DaemonSet](#9-deployment-vs-statefulset-vs-daemonset)
10. [Hands-on labs](#10-hands-on-labs)
11. [Break and fix](#11-break-and-fix)
12. [Commands cheat sheet](#12-commands-cheat-sheet)
13. [Quiz and interview questions](#13-quiz-and-interview-questions)

---

## Files in This Folder

```
module-21-daemonsets/
├── README.md                              ← you are here
├── manifests/
│   ├── 00-namespace.yaml                  ← namespace "day21"
│   ├── 01-node-agent.yaml                 ← one agent per worker, reads the node's /var/log/pods
│   ├── 02-node-agent-everywhere.yaml      ← same, plus the control plane (toleration)
│   ├── 03-gpu-plugin-subset.yaml          ← only on nodes labelled hardware=gpu
│   ├── 04-chatty-app.yaml                 ← an app that writes logs
│   ├── 05-log-collector.yaml              ← a tiny log collector: reads those logs per node
│   ├── 06-node-exporter-hostnetwork.yaml  ← answers on <node-IP>:9101 (hostNetwork)
│   └── 07-client.yaml                     ← busybox client for tests
├── broken/                                ← 4 DaemonSet mysteries (section 11)
│   ├── 01-not-on-every-node.yaml
│   ├── 02-hostport-clash.yaml
│   ├── 03-zero-desired.yaml
│   └── 04-update-does-nothing.yaml
└── scripts/
    ├── ds-map.sh                          ← node × DaemonSet grid: who runs where
    └── cleanup-nodes.sh                   ← remove the labs' node labels, uncordon
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-21-daemonsets`

> 🖥️ A multi-node kind cluster (1 control plane + 2 or 3 workers) from [Day 4](../module-04-kind-kubectl/README.md) or [Day 19](../module-19-scheduling/README.md).

---

## 1. The Problem: One Agent per Machine

Your cluster has 50 nodes. You need, **on each node**:

| Agent | Why it must be on every node |
|---|---|
| Log collector (Fluent Bit, Vector, OTel Collector) | Container logs are files **on each node's disk** |
| Metrics agent (Prometheus node-exporter) | CPU, disk and network stats belong to **that machine** |
| Network plugin (CNI: Calico, Cilium, kindnet) | Every node needs Pod networking (Day 13) |
| kube-proxy | Every node needs Service rules (Day 10) |
| Storage plugin (CSI node driver) | Disks are attached to **each node** (Day 16) |
| Security agent (Falco, antivirus, compliance) | Must watch **every** machine |

With a Deployment you'd guess `replicas: 50`, and the scheduler might still put 3 on one node and none on another. Add a node? Someone must remember to scale.

What you want: **"one per node, automatically, forever."**

---

## 2. What a DaemonSet Does

| Event | DaemonSet's reaction |
|---|---|
| Cluster has 3 eligible nodes | Exactly **3** Pods, one per node |
| A new node joins | A Pod is added **on that node**, automatically |
| A node is removed | Its Pod is garbage-collected |
| A Pod is deleted or crashes | It's recreated **on the same node** |
| A node becomes ineligible (label removed, taint added) | Its Pod is removed |

There's no `replicas` field. **The number of nodes is the number of Pods.**

### 🏢 Think of security guards in a company

| Company | Kubernetes |
|---|---|
| "One security guard at every building" | A DaemonSet |
| A new building opens → a guard is posted there on day one | A new node → a Pod appears |
| A building closes → its guard leaves | Node removed → Pod deleted |
| "Server rooms only" → a guard only at data-centre buildings | `nodeSelector` / node affinity |
| The head office is "restricted", unless you have a pass | Control-plane taint + toleration |
| Guards replaced one building at a time, never all at once | Rolling update with `maxUnavailable: 1` |

---

## 3. You Already Run DaemonSets

```bash
kubectl get daemonsets -A
```

```
NAMESPACE     NAME         DESIRED   CURRENT   READY   NODE SELECTOR
kube-system   kindnet      3         3         3       <none>
kube-system   kube-proxy   3         3         3       kubernetes.io/os=linux
```

On kind, **kindnet** (the CNI, Day 13) and **kube-proxy** (Day 10) are DaemonSets, which is why they're on every node, including the control plane. On a cloud you'll also see things like `aws-node`, `ebs-csi-node`, `azure-cns`, `fluent-bit` and `node-exporter`.

| Column | Meaning |
|---|---|
| DESIRED | How many nodes are **eligible** |
| CURRENT | Pods that exist |
| READY | Pods that are ready |
| UP-TO-DATE | Pods running the latest template |
| NODE SELECTOR | Restriction on which nodes (if any) |

---

## 4. Anatomy of a DaemonSet

It looks like a Deployment without `replicas`:

```yaml
apiVersion: apps/v1
kind: DaemonSet
metadata:
  name: node-agent
spec:
  selector:
    matchLabels: { app: node-agent }
  # no replicas!
  updateStrategy:                  # optional (default: RollingUpdate, maxUnavailable 1)
    type: RollingUpdate
    rollingUpdate:
      maxUnavailable: 1
  template:
    metadata:
      labels: { app: node-agent }
    spec:
      tolerations: []              # optional: also run on tainted nodes
      nodeSelector: {}             # optional: only some nodes
      containers:
        - name: agent
          image: busybox:1.36
          resources:
            requests: { cpu: 10m, memory: 16Mi }
          volumeMounts:
            - { name: pod-logs, mountPath: /host/var/log/pods, readOnly: true }
      volumes:
        - name: pod-logs
          hostPath: { path: /var/log/pods }   # a folder on the node itself
```

> 💡 Since Kubernetes 1.12, DaemonSet Pods are placed by the **normal scheduler**: the DaemonSet controller adds node affinity for one specific node to each Pod. So requests, taints and Pending events work just like Day 18–19.

---

## 5. Which Nodes? Taints, Tolerations and Selectors

A DaemonSet runs on every node where its Pod **would be allowed to run**:

| Rule | Effect |
|---|---|
| Node has a taint the Pod doesn't tolerate | **Skipped**. That's why your agent isn't on the control plane by default ([Lab 3](#lab-3-include-the-control-plane)) |
| `nodeSelector` / node affinity | Only matching nodes ([Lab 4](#lab-4-only-some-nodes)) |
| Node is cordoned (`unschedulable`) | DaemonSet Pods are **still** placed there: they tolerate it automatically |
| Node has memory/disk pressure, not-ready, unreachable | Tolerated automatically, so agents keep running when you need them most |

The tolerations Kubernetes adds automatically to DaemonSet Pods include `not-ready`, `unreachable`, `disk-pressure`, `memory-pressure`, `pid-pressure` and `unschedulable`. **Not** `control-plane`: add that yourself if the agent must run there.

> 💡 Many system DaemonSets (like kube-proxy and CNIs) tolerate **everything** with `- operator: Exists`. Do that only for agents that truly must run everywhere.

---

## 6. Talking to the Node: hostPath, hostNetwork, hostPort

Node agents usually need to see **the node itself**, not just their container:

| Setting | Gives the Pod | Used by |
|---|---|---|
| `hostPath` volume | A folder from the node's disk (e.g. `/var/log/pods`) | Log collectors, CSI drivers |
| `hostNetwork: true` | The node's network stack and IP: it listens on `<node-IP>:<port>` | node-exporter, CNIs, kube-proxy |
| `hostPort` | One port on the node forwarded to the Pod (without full host networking) | Agents that need a fixed per-node port |
| `hostPID: true` | Sees every process on the node | Security and monitoring agents |
| `privileged: true` | Almost full control of the node | CNIs, some security tools |

> ⚠️ **These are powerful.** A Pod with a writable `hostPath` to `/` or `privileged: true` can take over the node. Use `readOnly: true` wherever possible, mount only the folders you need, and keep these Pods in tightly controlled namespaces. Many clusters block them for normal apps with **Pod Security Admission** (a later topic).

> 💡 With `hostNetwork: true`, set `dnsPolicy: ClusterFirstWithHostNet` so the Pod can still resolve cluster names (Day 14).

---

## 7. Updating a DaemonSet

| `updateStrategy.type` | When you change the template |
|---|---|
| **RollingUpdate** (default) | Pods are replaced node by node automatically |
| **OnDelete** | Nothing happens until **you** delete each old Pod ([Broken #4](#11-break-and-fix)) |

RollingUpdate settings:

| Field | Default | Meaning |
|---|---|---|
| `maxUnavailable` | `1` | How many nodes may be **without** a ready agent during the update |
| `maxSurge` | `0` | Start the new Pod **before** stopping the old one on a node (no gap). Needs the two copies to coexist (careful with `hostPort`) |

```
maxUnavailable: 1 (default)   node-1: old ✗ → new ✓   then node-2 ...   (short gap per node)
maxSurge: 1, maxUnavailable: 0  node-1: old ✓ + new ✓ → old ✗           (no gap)
```

> 💡 On a 500-node cluster, `maxUnavailable: 1` means 500 sequential steps. Large clusters often use a percentage, like `maxUnavailable: 10%`.

```bash
kubectl rollout status ds/<name>
kubectl rollout history ds/<name>
kubectl rollout undo ds/<name>
```

---

## 8. Good Habits for Node Agents

| Habit | Why |
|---|---|
| **Small, accurate requests** | They're multiplied by every node: 200Mi × 100 nodes = 20Gi of capacity gone |
| **Memory limits** | A leaking agent on every node can hurt **every** node at once |
| `priorityClassName: system-node-critical` for truly critical agents (CNI, storage) | So they're not preempted or evicted before your apps |
| `readOnly` host mounts | Least privilege |
| Run in a dedicated namespace (`monitoring`, `logging`) | Clear ownership, tighter security rules |
| Test updates on a few nodes first | A bad agent update breaks **every node** |

### And when you drain a node

```bash
kubectl drain <node> --ignore-daemonsets
```

`drain` (Day 5) refuses to start without `--ignore-daemonsets` if DaemonSet Pods are present: evicting them is pointless, because the DaemonSet would recreate them on the same node immediately. With the flag, apps move away and the agents stay.

---

## 9. Deployment vs StatefulSet vs DaemonSet

| | Deployment | StatefulSet | DaemonSet |
|---|---|---|---|
| How many Pods | `replicas: N` | `replicas: N` | **One per eligible node** |
| Where | Wherever the scheduler likes | Wherever the scheduler likes | **Every** (matching) node |
| Names | Random | Ordered (`db-0`) | Random, one per node |
| Storage | Shared or none | One PVC per Pod | Usually the node's own folders (`hostPath`) |
| Scale by | Changing `replicas` | Changing `replicas` | **Adding or removing nodes** |
| Typical use | Web apps, APIs | Databases, queues | Logs, metrics, networking, storage, security agents |

---

## 10. Hands-on Labs

### Before you start

```bash
kubectl get nodes                     # control plane + 2 or 3 workers
kubectl apply -f manifests/00-namespace.yaml -f manifests/07-client.yaml
kubectl config set-context --current --namespace=day21   # so you can skip -n day21
```

---

### Lab 1: Find the DaemonSets you already run

```bash
kubectl get daemonsets -A
bash scripts/ds-map.sh kube-system
kubectl get ds kube-proxy -n kube-system -o jsonpath='{.spec.template.spec.tolerations}{"\n"}'
```

✅ **Expected:** `kindnet` and `kube-proxy` with DESIRED = your node count, a ✅ on **every** node in the grid, and a toleration list containing `{"operator":"Exists"}`: tolerate everything, so they run even on the control plane.

---

### Lab 2: Your first DaemonSet

```bash
kubectl apply -f manifests/01-node-agent.yaml
kubectl get ds node-agent
bash scripts/ds-map.sh
kubectl logs -l app=node-agent --prefix --tail=2
```

✅ **Expected:** `DESIRED` = number of **workers**, one Pod per worker, **none** on the control plane. Each log line names its own node: `agent on techudaan-worker2 sees 9 Pod log folders`. It's reading the **node's** disk through `hostPath`.

Delete one agent Pod:

```bash
kubectl delete pod $(kubectl get pods -l app=node-agent -o jsonpath='{.items[0].metadata.name}')
kubectl get pods -l app=node-agent -o wide
```

✅ **Expected:** a new agent Pod on **the same node**. Each node always has exactly one.

---

### Lab 3: Include the control plane

```bash
kubectl apply -f manifests/02-node-agent-everywhere.yaml
kubectl rollout status ds/node-agent
bash scripts/ds-map.sh
```

✅ **Expected:** `DESIRED` goes up by 1, and there's now an agent on the **control plane** too. The only change is a toleration for `node-role.kubernetes.io/control-plane`.

---

### Lab 4: Only some nodes

```bash
kubectl apply -f manifests/03-gpu-plugin-subset.yaml
kubectl get ds gpu-plugin
```

✅ **Expected:** `DESIRED 0`. No node has `hardware=gpu`. No error: a DaemonSet with nothing to do is valid.

"Add a GPU node" by labelling one:

```bash
W1=$(kubectl get nodes -l '!node-role.kubernetes.io/control-plane' -o jsonpath='{.items[0].metadata.name}')
W2=$(kubectl get nodes -l '!node-role.kubernetes.io/control-plane' -o jsonpath='{.items[1].metadata.name}')
kubectl label node $W1 hardware=gpu
sleep 3; bash scripts/ds-map.sh
kubectl label node $W2 hardware=gpu
sleep 3; bash scripts/ds-map.sh
```

✅ **Expected:** one `gpu-plugin` Pod appears on each node **the moment** it gets the label. That's exactly what happens when a real GPU node joins a cluster.

Now "remove" one:

```bash
kubectl label node $W1 hardware-
sleep 5; bash scripts/ds-map.sh
```

✅ **Expected:** the Pod on that node is **deleted** automatically.

---

### Lab 5: A real log collector

```bash
kubectl apply -f manifests/04-chatty-app.yaml -f manifests/05-log-collector.yaml
kubectl rollout status deployment/chatty
kubectl rollout status ds/log-collector
sleep 15
kubectl logs -l app=log-collector --prefix --tail=6
```

✅ **Expected:** each collector prints `===== collected on <its node>` followed by the latest `order #N placed by chatty-...` lines, but **only from the chatty Pods on its own node**. Together they cover the whole cluster.

See where those logs physically live:

```bash
kubectl exec $(kubectl get pods -l app=log-collector -o jsonpath='{.items[0].metadata.name}') -- ls /host/var/log/pods | grep chatty
```

✅ **Expected:** folders like `day21_chatty-xxxx_<uid>`. That's what `kubectl logs` reads behind the scenes, and what Fluent Bit or Vector would ship to Elasticsearch, Loki or a cloud logging service.

---

### Lab 6: Rolling update, one node at a time

```bash
kubectl set image ds/node-agent agent=busybox:1.37
kubectl rollout status ds/node-agent
kubectl get pods -l app=node-agent -w     # Ctrl+C when done
```

✅ **Expected:** one node at a time: the old Pod terminates, the new one starts, then the next node. (`maxUnavailable: 1`.)

Now the no-gap version:

```bash
kubectl patch ds node-agent -p '{"spec":{"updateStrategy":{"rollingUpdate":{"maxSurge":1,"maxUnavailable":0}}}}'
kubectl set image ds/node-agent agent=busybox:1.36
kubectl get pods -l app=node-agent -o wide -w     # Ctrl+C when done
```

✅ **Expected:** on each node, the **new** Pod starts first, so for a moment there are **two** agents on that node, then the old one goes. No node is ever without an agent.

```bash
kubectl rollout history ds/node-agent
```

---

### Lab 7: The node-exporter pattern (hostNetwork)

```bash
kubectl apply -f manifests/06-node-exporter-hostnetwork.yaml
kubectl rollout status ds/mini-exporter
kubectl get pods -l app=mini-exporter -o wide
kubectl get nodes -o wide
```

✅ **Expected:** each exporter Pod's **IP is the node's IP**, not a `10.244.x.x` Pod IP. It's using the node's network.

Scrape every node, like Prometheus would:

```bash
for IP in $(kubectl get pods -l app=mini-exporter -o jsonpath='{.items[*].status.podIP}'); do
  kubectl exec client -- wget -qO- -T 3 http://$IP:9101
done
```

✅ **Expected:** one line per node: `node=techudaan-worker load=0.42 uptime_s=...`.

---

### Lab 8: Draining a node with DaemonSets

```bash
NODE=$(kubectl get pods -l app=node-agent -o jsonpath='{.items[0].spec.nodeName}')
kubectl drain $NODE --delete-emptydir-data 2>&1 | tail -3
```

✅ **Expected:** **refused**: `cannot delete DaemonSet-managed Pods (use --ignore-daemonsets...)` (and possibly also `cannot delete Pods that declare no controller`, if `client` runs there).

```bash
kubectl drain $NODE --ignore-daemonsets --delete-emptydir-data --force
kubectl get pods -o wide | grep $NODE
```

> 💡 `--force` is needed only if our bare `client` Pod happens to be on that node: drain refuses to delete Pods that **no controller** will recreate. With `--force` it's deleted for good. One more reason real apps always run under a Deployment or similar.

✅ **Expected:** `chatty` Pods moved off the node; the DaemonSet Pods (`node-agent`, `log-collector`, `mini-exporter`) are **still there**. The node is cordoned, but agents keep watching it.

```bash
kubectl uncordon $NODE
```

---

### Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace day21
bash scripts/cleanup-nodes.sh
```

---

## 11. Break and Fix

```bash
kubectl apply -f manifests/00-namespace.yaml
```

| # | File | Setup | Symptom |
|---|---|---|---|
| 1 | `01-not-on-every-node.yaml` | none | Must run on **every** node, but `DESIRED` is one less than your node count |
| 2 | `02-hostport-clash.yaml` | `manifests/06-node-exporter-hostnetwork.yaml` running | Every Pod of the new DaemonSet is `Pending` |
| 3 | `03-zero-desired.yaml` | none | `DESIRED 0`, no Pods, no error |
| 4 | `04-update-does-nothing.yaml` | follow the steps in the file | The DaemonSet says the new image; the Pods still run the old one |

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 Missing the control plane.** The control-plane node is tainted `node-role.kubernetes.io/control-plane:NoSchedule`, and DaemonSets only tolerate the taints Kubernetes adds automatically, not this one. Add:

```yaml
      tolerations:
        - key: node-role.kubernetes.io/control-plane
          operator: Exists
          effect: NoSchedule
```

(Managed clusters like EKS, AKS and GKE hide the control plane, so there "every node" means every worker.)

**#2 hostPort clash.** `mini-exporter` already holds port **9101 on every node**. Two Pods can't own the same port on the same node:

```bash
kubectl describe pod -l app=team-exporter | grep -A3 Events
# ... node(s) didn't have free ports for the requested pod ports
```

Pick another port (e.g. `9102`), or better, agree on one shared exporter. This is also why `maxSurge` updates don't work for DaemonSets that use `hostPort`: the new Pod can't start while the old one holds the port.

**#3 nodeSelector matches no node.** `node-type: storage` doesn't exist on any node. `DESIRED 0` is the DaemonSet's honest answer: "no eligible nodes". Check `kubectl get nodes --show-labels`, then label the intended nodes (`kubectl label node <n> node-type=storage`) or fix the selector. The Pods appear immediately.

**#4 OnDelete.** With `updateStrategy: OnDelete`, changing the template updates **nothing** automatically; each Pod picks up the new template only when you delete it:

```bash
kubectl delete pod -l app=metrics-agent    # all at once; or one at a time, safer
```

Or switch to `RollingUpdate`: `kubectl patch ds metrics-agent -p '{"spec":{"updateStrategy":{"type":"RollingUpdate"}}}'`. Some teams **choose** OnDelete for critical agents (like a CNI) so updates happen only during a maintenance window. It's a feature, as long as you know it's on.

</details>

Clean up: `kubectl delete namespace day21`

---

## 12. Commands Cheat Sheet

| Task | Command |
|---|---|
| All DaemonSets | `kubectl get daemonsets -A` (short: `ds`) |
| Details + events | `kubectl describe ds <name>` |
| Which node runs which Pod | `kubectl get pods -l <selector> -o wide` · `bash scripts/ds-map.sh` |
| Logs from all agents | `kubectl logs -l <selector> --prefix --tail=5` |
| Update image | `kubectl set image ds/<name> <container>=<image>` |
| Watch / history / undo | `kubectl rollout status ds/<name>` · `history` · `undo` |
| Restart all agents | `kubectl rollout restart ds/<name>` |
| Add a node to a subset | `kubectl label node <n> hardware=gpu` |
| Drain a node | `kubectl drain <n> --ignore-daemonsets --delete-emptydir-data` |
| Field docs | `kubectl explain daemonset.spec.updateStrategy` |

---

## 13. Quiz and Interview Questions

### Self-check quiz

1. How is a DaemonSet different from a Deployment with `replicas` equal to the number of nodes?
2. Why doesn't your DaemonSet run on the control-plane node by default?
3. A DaemonSet has `nodeSelector: {hardware: gpu}` and you label a new node `hardware=gpu`. What happens?
4. What does `DESIRED 0` on a DaemonSet usually mean?
5. Name three things that are usually DaemonSets in a cluster.
6. What's the difference between `maxUnavailable: 1` and `maxSurge: 1, maxUnavailable: 0`?
7. Why does `kubectl drain` need `--ignore-daemonsets`?
8. Why do DaemonSet Pods often use `hostPath` or `hostNetwork`, and what's the risk?

<details>
<summary>Answers</summary>

1. A DaemonSet guarantees exactly one Pod per eligible node and follows nodes as they're added or removed. A Deployment's Pods can land anywhere, several per node, and don't track the node count.
2. The control plane has a `NoSchedule` taint the DaemonSet's Pods don't tolerate. Add a toleration.
3. A DaemonSet Pod is created on that node automatically.
4. No node matches its nodeSelector/affinity, or every node has an untolerated taint.
5. Any of: CNI plugin, kube-proxy, log collector, node-exporter, CSI node driver, security agent.
6. With `maxUnavailable: 1` the old Pod on a node stops before the new one starts (a short gap). With `maxSurge: 1, maxUnavailable: 0` the new Pod starts first, so there's no gap.
7. DaemonSet Pods would be recreated on the same node immediately, so evicting them is pointless; drain refuses unless you confirm it should skip them.
8. They need to see the node itself (its log files, its network, its metrics). The risk: broad host access can let a compromised Pod take over the node, so mount read-only, minimise privileges and restrict where they run.

</details>

### 🎤 Interview questions

- What is a DaemonSet? Give real examples from a production cluster.
- How does a DaemonSet decide which nodes to run on?
- How would you run an agent only on GPU nodes? On every node including the control plane?
- How do you update a DaemonSet safely on a 300-node cluster?
- How do logs get from a container to a central logging system in Kubernetes?
- What are the security risks of DaemonSets, and how do you reduce them?
- What's the difference between a DaemonSet and a static Pod?

---

➡️ **Next:** Day 22: Jobs and CronJobs: work that runs to completion, once or on a schedule.
