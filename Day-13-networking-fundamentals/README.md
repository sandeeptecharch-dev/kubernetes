# Day 13: Networking Fundamentals 🌐

> Every Pod gets its own IP. Any Pod can reach any other Pod, on any node, without NAT. Services, DNS and NetworkPolicies sit on top of that one simple rule. Today you open up the cluster's network, follow a packet from Pod to Pod and across nodes, read the routing table of a real node, and then **lock it down** with a NetworkPolicy.

⏱️ **Time:** about 2 hours · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** beginner → intermediate

🏠 [Course home](../README.md) · ⬅️ [Day 12: ConfigMaps & Secrets](../module-12-configmaps-secrets/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [Why networking feels hard](#1-why-networking-feels-hard)
2. [The Kubernetes network model: 3 rules](#2-the-kubernetes-network-model-3-rules)
3. [Three IP ranges you must know](#3-three-ip-ranges-you-must-know)
4. [The 4 kinds of traffic](#4-the-4-kinds-of-traffic)
5. [Inside a node: veth, bridge and routes](#5-inside-a-node-veth-bridge-and-routes)
6. [Who builds all this? CNI and kube-proxy](#6-who-builds-all-this-cni-and-kube-proxy)
7. [DNS inside the cluster](#7-dns-inside-the-cluster)
8. [NetworkPolicy: the firewall](#8-networkpolicy-the-firewall)
9. [Hands-on labs](#9-hands-on-labs)
10. [Break and fix](#10-break-and-fix)
11. [Network debugging checklist](#11-network-debugging-checklist)
12. [Commands cheat sheet](#12-commands-cheat-sheet)
13. [Quiz and interview questions](#13-quiz-and-interview-questions)

---

## Files in This Folder

```
module-13-networking-fundamentals/
├── README.md                          ← you are here
├── manifests/
│   ├── 00-namespace.yaml              ← namespace "day13" for all labs
│   ├── 01-two-container-pod.yaml      ← 2 containers sharing one IP and localhost
│   ├── 02-whoami-daemonset.yaml       ← one Pod per node that says its name, IP and node
│   ├── 03-clients.yaml                ← "client" (role=frontend) and "stranger" (no label)
│   ├── 04-netpol-default-deny.yaml    ← block all incoming traffic in the namespace
│   └── 05-netpol-allow-frontend.yaml  ← allow only role=frontend → whoami:80
├── broken/                            ← 4 network mysteries to solve (section 10)
│   ├── 01-port-conflict.yaml
│   ├── 02-listens-on-localhost.yaml
│   ├── 03-netpol-label-typo.yaml
│   └── 04-egress-blocks-dns.yaml
└── scripts/
    ├── net-map.sh                     ← map of node IPs, Pod ranges, Pod IPs, Service IPs
    └── conn-test.sh                   ← who can reach whom: OK / BLOCKED matrix
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-13-networking-fundamentals`

> 🖥️ Use a **multi-node** kind cluster (1 control plane + 2 workers) from [Day 4](../module-04-kind-kubectl/README.md). Cross-node traffic is the interesting part.

---

## 1. Why Networking Feels Hard

On one laptop, networking is simple: apps talk on `localhost`. In a cluster you have:

- many **machines** (nodes), each with its own IP
- hundreds of **Pods** that move between machines and change IPs
- **Services** with IPs that no machine actually owns (Day 10)
- names like `backend.shop` that must turn into IPs
- and security asking: *"Why can every Pod talk to the database?"*

The good news: Kubernetes defines **one simple model**, and everything else is built on top of it. Learn the model and the rest makes sense.

---

## 2. The Kubernetes Network Model: 3 Rules

Every Kubernetes cluster, on any cloud, with any network plugin, must follow these rules:

| # | Rule | What it means for you |
|---|---|---|
| 1 | **Every Pod gets its own IP** | No port juggling: two Pods can both listen on port 80 |
| 2 | **Pods can reach all other Pods without NAT**, even on other nodes | The IP a Pod sees for itself is the IP others use to reach it |
| 3 | **Nodes can reach all Pods** (and Pods can reach nodes) without NAT | The kubelet can health-check any Pod on its node |

And inside a Pod:

| Rule | What it means |
|---|---|
| **Containers in a Pod share one network** | Same IP, same `localhost`, same ports. Two containers in one Pod can't both use port 80 ([Broken #1](#10-break-and-fix)) |

### 🏢 Think of a big office campus

| Office campus | Kubernetes |
|---|---|
| Each building has a street address | Each **node** has a node IP |
| Each building owns a block of desk numbers (Building A: desks 100–199) | Each node owns a **podCIDR** (a range of Pod IPs) |
| Every desk has its own extension number | Every **Pod** has its own IP |
| People at the same desk share a phone | **Containers** in a Pod share one IP and `localhost` |
| Dial any extension directly, even in another building | Pod-to-Pod with **no NAT**, across nodes |
| Reception number that forwards to whoever's free | A **Service** (ClusterIP) |
| The internal phone directory | **CoreDNS** |
| Security guards: "only the finance team enters this floor" | **NetworkPolicy** |

---

## 3. Three IP Ranges You Must Know

A cluster uses three separate IP ranges. Mixing them up is the #1 source of networking confusion.

| Range | Example (kind defaults) | Who gives it out | Real or virtual? |
|---|---|---|---|
| **Node IPs** | `172.18.0.2`, `172.18.0.3` | Your network / cloud VPC / Docker for kind | Real machines |
| **Pod IPs** (cluster CIDR) | `10.244.0.0/16`, split into one `/24` per node | The cluster, via the CNI plugin | Real interfaces inside each Pod |
| **Service IPs** (service CIDR) | `10.96.0.0/16` | The API server | **Virtual**: no interface has them. kube-proxy rules catch them |

```
Node techudaan-worker   172.18.0.3   podCIDR 10.244.1.0/24 → Pods 10.244.1.x
Node techudaan-worker2  172.18.0.4   podCIDR 10.244.2.0/24 → Pods 10.244.2.x
Service whoami          10.96.123.45 (virtual)
```

> 💡 Glance at an IP and you know what it is: `10.244.2.7` is a Pod on worker2; `10.96.x.x` is a Service.

> ⚠️ In real projects these ranges must **not overlap** with each other or with your company network/VPN. Changing them later means rebuilding the cluster. Platform teams plan them up front.

---

## 4. The 4 Kinds of Traffic

### ① Container → container (same Pod)

```
┌──────────── Pod 10.244.1.5 ────────────┐
│  web (nginx :80)  ◀──localhost──  helper │
└──────────────────────────────────────────┘
```

Same network namespace. Just use `localhost:<port>`. This is how **sidecars** work (log shippers, proxies).

### ② Pod → Pod

```
Same node:     Pod A ──▶ node's bridge ──▶ Pod B

Across nodes:  Pod A (10.244.1.5) ──▶ node 1 ──route──▶ node 2 ──▶ Pod B (10.244.2.7)
               "10.244.2.0/24 lives on node 2"
```

The packet keeps its **real Pod IPs** end to end. Pod B sees the request coming from `10.244.1.5`, not from node 1 ([Lab 4](#lab-4-prove-there-is-no-nat)).

### ③ Pod → Service

```
Pod ──▶ 10.96.123.45:80 (ClusterIP) ──kube-proxy rules──▶ one ready Pod, e.g. 10.244.2.7:80
```

You learned this on Day 10. Today you'll see the actual rules on a node ([Lab 6](#lab-6-see-kube-proxys-rules)).

### ④ Outside world → Service

```
User ──▶ Load balancer / NodePort / Ingress ──▶ Service ──▶ Pod
```

NodePort and LoadBalancer were Day 10. Ingress and Gateway API come later in the course.

---

## 5. Inside a Node: veth, bridge and routes

What actually happens when a Pod starts? The CNI plugin builds this:

```
                         NODE  (172.18.0.3, podCIDR 10.244.1.0/24)
 ┌──────────────────────────────────────────────────────────────────┐
 │  Pod A  10.244.1.5          Pod B  10.244.1.6                      │
 │  ┌──────────┐               ┌──────────┐                           │
 │  │  eth0    │               │  eth0    │   ← inside each Pod       │
 │  └────┬─────┘               └────┬─────┘                           │
 │       │ veth pair                │ veth pair  ← a "virtual cable"  │
 │  ┌────┴──────────────────────────┴────┐                            │
 │  │    node's network (bridge/routes)   │                            │
 │  └─────────────────┬──────────────────┘                            │
 │   route table:     │                                                │
 │   10.244.1.x → local Pods                                           │
 │   10.244.2.0/24 via 172.18.0.4  (the node that owns those Pods)    │
 │                 eth0 (172.18.0.3) ─────────────▶ other nodes       │
 └──────────────────────────────────────────────────────────────────┘
```

| Piece | Job |
|---|---|
| **Network namespace** | Gives each Pod its own private network stack: its own `eth0`, IP and routing table |
| **veth pair** | A virtual cable: one end is `eth0` inside the Pod, the other end lives on the node |
| **Bridge or routes on the node** | Connects the local Pods |
| **Route per remote podCIDR** | "Pods `10.244.2.x` are on node `172.18.0.4`" (or an **overlay** tunnel such as VXLAN that wraps packets between nodes) |

You'll read a real node's routing table in [Lab 5](#lab-5-look-inside-a-node).

---

## 6. Who Builds All This? CNI and kube-proxy

Kubernetes **defines** the network model but doesn't implement it. Plugins do:

| Component | Day 3 recap | Networking job |
|---|---|---|
| **CNI plugin** | Component 09 | Gives each Pod an IP from the node's podCIDR, creates the veth, sets up routes or an overlay between nodes. Many also enforce NetworkPolicy |
| **kube-proxy** | Component 07 | Turns Service IPs into real Pod IPs with iptables / IPVS / nftables rules on every node |
| **CoreDNS** | Component 08 | Turns names (`whoami.day13`) into Service IPs |
| **kubelet** | Component 05 | Asks the CNI plugin to set up networking for each new Pod |

Popular CNI plugins:

| CNI | Known for |
|---|---|
| **kindnet** | kind's default. Simple routes between nodes |
| **Calico** | Very common. Strong NetworkPolicy support, routing or overlay |
| **Cilium** | eBPF-based, fast, deep observability, can replace kube-proxy |
| **Flannel** | Simple overlay. **Doesn't enforce NetworkPolicy** by itself |
| **AWS VPC CNI / Azure CNI / GKE** | Cloud versions: Pods get IPs from the cloud network |

> ⚠️ A NetworkPolicy does **nothing** if the CNI doesn't enforce it, and there's **no error**. Always test your policies ([Lab 8](#lab-8-networkpolicy-lock-it-down) shows how).

---

## 7. DNS Inside the Cluster

Every Pod gets this `/etc/resolv.conf` (from the kubelet):

```
nameserver 10.96.0.10                                         ← the kube-dns Service (CoreDNS)
search day13.svc.cluster.local svc.cluster.local cluster.local ← tried in order for short names
options ndots:5
```

| You type | What's tried | Result |
|---|---|---|
| `whoami` | `whoami.day13.svc.cluster.local` first | ✅ (same namespace) |
| `whoami.day13` | `whoami.day13.day13.svc...` ❌, then `whoami.day13.svc.cluster.local` ✅ | ✅ (any namespace) |
| `whoami.day13.svc.cluster.local` | itself | ✅ always |

What gets a DNS name:

| Record | Name | Returns |
|---|---|---|
| Service | `<svc>.<ns>.svc.cluster.local` | the ClusterIP |
| Headless Service | same | every ready Pod IP (Day 10) |
| Pod (rarely used) | `10-244-1-5.<ns>.pod.cluster.local` | the Pod IP |

> 💡 `ndots:5` means a name with fewer than 5 dots goes through the search list first. Calling an outside name like `api.github.com` can trigger several failed internal lookups before the real one. In busy apps, writing names with a trailing dot (`api.github.com.`) or tuning `dnsConfig` avoids that.

---

## 8. NetworkPolicy: the Firewall

By default, Kubernetes networking is **wide open**: every Pod can talk to every Pod in every namespace. Fine for learning; scary in production. A compromised frontend Pod could talk straight to the payments database.

A **NetworkPolicy** is a firewall rule written with **labels** (Day 11):

```yaml
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata:
  name: allow-frontend-to-whoami
spec:
  podSelector:              # WHO is protected
    matchLabels:
      app: whoami
  policyTypes: [Ingress]    # which direction: Ingress (in), Egress (out), or both
  ingress:
    - from:                 # WHO may come in
        - podSelector:
            matchLabels:
              role: frontend
      ports:                # on WHICH port
        - protocol: TCP
          port: 80
```

### How the rules work

| Rule | Meaning |
|---|---|
| No policy selects a Pod | Everything allowed (the default) |
| A policy selects a Pod for **Ingress** | Only listed incoming traffic is allowed; the rest is dropped |
| `podSelector: {}` with no rules | Deny everything for every Pod in the namespace: a **default deny** |
| Several policies select the same Pod | Their allow lists **add up**. There are no "deny" rules |
| Egress policy | Same idea for **outgoing** traffic. Remember to allow **DNS** (port 53) or names stop working ([Broken #4](#10-break-and-fix)) |

`from` / `to` can use:

| Selector | Matches |
|---|---|
| `podSelector` | Pods with those labels, in the **same** namespace |
| `namespaceSelector` | All Pods in namespaces with those labels |
| both in **one** item | Pods with those labels **in** those namespaces (AND) |
| `ipBlock` | An IP range, e.g. an office network |

> 🔑 **Production pattern:** apply a default deny to each namespace, then add small "allow" policies for each real connection. Zero trust, built with labels.

---

## 9. Hands-on Labs

### Before you start

```bash
kubectl get nodes        # ideally 3: control plane + 2 workers
kubectl apply -f manifests/00-namespace.yaml
kubectl config set-context --current --namespace=day13   # so you can skip -n day13
kubectl apply -f manifests/02-whoami-daemonset.yaml -f manifests/03-clients.yaml
kubectl rollout status daemonset/whoami
```

---

### Lab 1: Map the three IP ranges

```bash
bash scripts/net-map.sh
```

✅ **Expected:**

- **Nodes:** IPs like `172.18.0.x`, each with its own `POD-CIDR` (`10.244.0.0/24`, `10.244.1.0/24`, ...)
- **Pods:** each `whoami` Pod has an IP **inside its node's podCIDR**
- **Services:** `whoami` and `kube-dns` have `10.96.x.x` addresses

🤔 **Check:** pick a Pod, note its node, and confirm its IP falls in that node's podCIDR.

---

### Lab 2: Two containers, one network

```bash
kubectl apply -f manifests/01-two-container-pod.yaml
kubectl logs shared-net -c helper -f        # Ctrl+C to stop
```

✅ **Expected:** `helper -> localhost:80 says <title>Welcome to nginx!</title>`. The helper reaches nginx on **localhost**: they share one network.

```bash
kubectl exec shared-net -c helper -- ip addr show eth0
kubectl get pod shared-net -o jsonpath='{.status.podIP}{"\n"}'
```

✅ **Expected:** the same IP. One Pod = one IP, however many containers it has.

---

### Lab 3: Pod to Pod, same node and across nodes

```bash
kubectl get pods -l app=whoami -o wide
kubectl get pod client -o wide              # which node is the client on?
```

Call every whoami Pod directly by IP:

```bash
for IP in $(kubectl get pods -l app=whoami -o jsonpath='{.items[*].status.podIP}'); do
  kubectl exec client -- wget -qO- http://$IP
done
```

✅ **Expected:** one line per node, e.g. `pod=whoami-x2k9p ip=10.244.2.4 node=techudaan-worker2`. Some are on the client's node, some on others. **They all just work**, no ports to map, no NAT to configure.

---

### Lab 4: Prove there is no NAT

```bash
CLIENT_IP=$(kubectl get pod client -o jsonpath='{.status.podIP}')
TARGET=$(kubectl get pods -l app=whoami -o jsonpath='{.items[0].metadata.name}')
TARGET_IP=$(kubectl get pod $TARGET -o jsonpath='{.status.podIP}')
echo "client is $CLIENT_IP, calling $TARGET ($TARGET_IP)"
kubectl exec client -- wget -qO- http://$TARGET_IP
kubectl logs $TARGET --tail=1
```

✅ **Expected:** the nginx access log starts with **the client Pod's IP**, even when the two Pods are on different nodes. The packet arrived with its original source address: **no NAT** (rule 2).

---

### Lab 5: Look inside a node

kind nodes are Docker containers, so you can open a shell in one:

```bash
kubectl get pods -l app=whoami -o wide       # pick a node name, e.g. techudaan-worker
docker exec techudaan-worker ip route
```

✅ **Expected** (your IPs may differ):

```
10.244.0.0/24 via 172.18.0.2 dev eth0      ← Pods on the control plane
10.244.2.0/24 via 172.18.0.4 dev eth0      ← Pods on worker2
10.244.1.2 dev vethXXXX scope host          ← a Pod on THIS node, via its veth
```

That's cross-node Pod networking: **one route per other node's podCIDR**. kindnet set these up.

```bash
docker exec techudaan-worker ip -brief link | grep veth     # one veth per local Pod
kubectl exec client -- ip route                              # the Pod's own view
```

✅ **Expected:** inside the Pod, everything just goes out through `eth0`. The Pod doesn't need to know anything about nodes.

> 🪟 Using a different cluster tool? Lab 5 is kind-specific (`docker exec`). On cloud clusters, nodes are VMs and the routes look different (often the cloud network routes Pod IPs directly).

---

### Lab 6: See kube-proxy's rules

```bash
kubectl get svc whoami
docker exec techudaan-worker iptables-save -t nat | grep -i "day13/whoami" | head
```

✅ **Expected:** rules mentioning `day13/whoami` and the ClusterIP. One `KUBE-SVC-...` chain for the Service jumps at random to one `KUBE-SEP-...` chain per Pod (the "service endpoints"). That's the load balancing from Day 10, written as firewall rules.

> 💡 If your cluster runs kube-proxy in `nftables` or `ipvs` mode, or uses Cilium without kube-proxy, this command shows nothing. The idea is the same; the tool is different.

---

### Lab 7: DNS from inside a Pod

```bash
kubectl exec client -- cat /etc/resolv.conf
kubectl get svc kube-dns -n kube-system
kubectl exec client -- nslookup whoami.day13.svc.cluster.local
kubectl exec client -- wget -qO- http://whoami
```

✅ **Expected:** `nameserver` matches the `kube-dns` ClusterIP; the lookup returns the `whoami` ClusterIP; the short name works because of the `search` line.

Look at a Pod's DNS name too:

```bash
IP=$(kubectl get pods -l app=whoami -o jsonpath='{.items[0].status.podIP}')
kubectl exec client -- nslookup $(echo $IP | tr . -).day13.pod.cluster.local
```

---

### Lab 8: NetworkPolicy: lock it down

Start with everything open:

```bash
bash scripts/conn-test.sh
```

✅ **Expected:** both `client` and `stranger` reach every whoami Pod and the Service: **all OK**. That's the default.

**Step 1: default deny.**

```bash
kubectl apply -f manifests/04-netpol-default-deny.yaml
bash scripts/conn-test.sh
```

✅ **Expected:** **everything BLOCKED**, for both clients.

> ⚠️ **If it all still says OK**, your CNI isn't enforcing NetworkPolicy. Recent kind versions (v0.24 and later) do; older ones and Flannel don't. Check with `kind version`, or install Calico or Cilium. This is exactly why you always **test** policies.

**Step 2: open one door.**

```bash
kubectl apply -f manifests/05-netpol-allow-frontend.yaml
bash scripts/conn-test.sh
```

✅ **Expected:**

```
client     10.244.1.4          ✅ OK
client     whoami.day13...     ✅ OK
stranger   10.244.1.4          ❌ BLOCKED / FAILED
stranger   whoami.day13...     ❌ BLOCKED / FAILED
```

Only Pods with `role=frontend` get in. Prove it's **all about the label**:

```bash
kubectl label pod stranger role=frontend
bash scripts/conn-test.sh          # stranger is now OK
kubectl label pod stranger role-
```

```bash
kubectl get networkpolicy
kubectl describe networkpolicy allow-frontend-to-whoami
```

---

### Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace day13
```

---

## 10. Break and Fix

Start fresh for each one:

```bash
kubectl delete namespace day13 --ignore-not-found
kubectl apply -f manifests/00-namespace.yaml -f manifests/02-whoami-daemonset.yaml -f manifests/03-clients.yaml
```

| # | File | Setup | Symptom |
|---|---|---|---|
| 1 | `01-port-conflict.yaml` | none | `1/2` ready, one container in `CrashLoopBackOff` |
| 2 | `02-listens-on-localhost.yaml` | none | Works from inside the Pod; `Connection refused` from anywhere else |
| 3 | `03-netpol-label-typo.yaml` | apply `manifests/04-netpol-default-deny.yaml` first | `client` (role=frontend) is still blocked |
| 4 | `04-egress-blocks-dns.yaml` | none | `client` reaches a whoami **Pod IP**, but `http://whoami` fails with `bad address` |

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 Port conflict.** Both containers are nginx, both listen on port 80, and containers in a Pod **share one network**. The second one fails:

```bash
kubectl logs two-webs -c web-b     # bind() to 0.0.0.0:80 failed (98: Address in use)
```

Fix: give the second container a different port (via its config), or, more likely, put them in **separate Pods**. Only tightly coupled helpers (sidecars) belong in one Pod.

**#2 App listens on localhost.** `httpd -p 127.0.0.1:8080` only accepts connections from inside the Pod. Pod IPs and Services arrive on `eth0`, not `localhost`. Test:

```bash
kubectl exec shy-app -- wget -qO- http://localhost:8080          # works
kubectl exec client -- wget -qO- -T 3 http://shy-app              # Connection refused
kubectl exec shy-app -- netstat -tln                              # 127.0.0.1:8080
```

Fix: listen on all interfaces: `-p 8080` (or `0.0.0.0:8080`). Very common with apps whose default is `127.0.0.1` (Flask, Node dev servers, Spring with `server.address`).

**#3 Label typo in the policy.** The policy allows `role: front-end`, but the client has `role: frontend`. Nothing matches, so nothing is allowed, and there's **no error**. Compare with `kubectl get pods --show-labels`. Fix the label and apply. Policies are only as good as your labels (Day 11).

**#4 Egress policy blocks DNS.** The policy allows the client to send traffic **only** to whoami Pods on port 80. DNS queries go to CoreDNS on port **53**, which is now blocked. Pod IPs still work; names don't. Add a DNS rule:

```yaml
  egress:
    - to:
        - podSelector:
            matchLabels:
              app: whoami
      ports:
        - { protocol: TCP, port: 80 }
    - to:
        - namespaceSelector:
            matchLabels:
              kubernetes.io/metadata.name: kube-system
          podSelector:
            matchLabels:
              k8s-app: kube-dns
      ports:
        - { protocol: UDP, port: 53 }
        - { protocol: TCP, port: 53 }
```

Every egress policy in real life starts with "allow DNS".

</details>

Clean up: `kubectl delete namespace day13`

---

## 11. Network Debugging Checklist

"Pod A can't reach B." Go top to bottom:

| # | Question | Command |
|---|---|---|
| 1 | Is the target Pod Running **and Ready**? | `kubectl get pods -o wide` |
| 2 | Does the app answer **inside** its own Pod? | `kubectl exec <target> -- wget -qO- localhost:<port>` |
| 3 | Is it listening on **all** interfaces, not `127.0.0.1`? | `kubectl exec <target> -- netstat -tln` |
| 4 | Does the **Pod IP** work from the caller? | `kubectl exec <caller> -- wget -qO- -T 3 <pod-ip>:<port>` |
| 5 | Does the **Service** have endpoints? | `kubectl get endpointslices -l kubernetes.io/service-name=<svc>` |
| 6 | Does the **name** resolve? | `kubectl exec <caller> -- nslookup <svc>.<ns>.svc.cluster.local` |
| 7 | Is a **NetworkPolicy** in the way? | `kubectl get networkpolicy -A`, then `describe` |
| 8 | Is the CNI healthy? | `kubectl get pods -n kube-system` (CNI and CoreDNS Pods Running?) |

Step 4 is the great divider. Pod IP works but the name doesn't → DNS or Service problem. Pod IP doesn't work either → app, port, NetworkPolicy or CNI problem.

---

## 12. Commands Cheat Sheet

| Task | Command |
|---|---|
| Pod IPs and nodes | `kubectl get pods -o wide` |
| Each node's Pod range | `kubectl get nodes -o custom-columns=NAME:.metadata.name,CIDR:.spec.podCIDR` |
| A Pod's interfaces | `kubectl exec <pod> -- ip addr` |
| A Pod's routes | `kubectl exec <pod> -- ip route` |
| A Pod's DNS config | `kubectl exec <pod> -- cat /etc/resolv.conf` |
| DNS lookup | `kubectl exec <pod> -- nslookup <svc>.<ns>.svc.cluster.local` |
| Listening ports | `kubectl exec <pod> -- netstat -tln` |
| Quick HTTP test | `kubectl exec <pod> -- wget -qO- -T 3 http://<ip-or-name>:<port>` |
| Throwaway debug Pod | `kubectl run tmp --rm -it --restart=Never --image=busybox:1.36 -- sh` |
| Node routes (kind) | `docker exec <node> ip route` |
| kube-proxy rules (kind) | `docker exec <node> iptables-save -t nat \| grep <svc>` |
| Policies | `kubectl get networkpolicy` · `kubectl describe networkpolicy <name>` |

> 💡 For heavier debugging, many engineers use the `nicolaka/netshoot` image, which bundles curl, dig, tcpdump, ss and more. It's large, so we use busybox in the labs.

---

## 13. Quiz and Interview Questions

### Self-check quiz

1. What are the 3 rules of the Kubernetes network model?
2. Two containers in the same Pod both want port 80. What happens?
3. What's the difference between a Pod IP and a Service IP?
4. How does a packet get from a Pod on node 1 to a Pod on node 2 in a kind cluster?
5. A Pod on node 1 calls a Pod on node 2. Which source IP does the target see?
6. What does `podSelector: {}` with no rules do in a NetworkPolicy?
7. You applied a NetworkPolicy and nothing changed. Name two possible reasons.
8. After adding an egress policy, Pod IPs work but names don't. Why?

<details>
<summary>Answers</summary>

1. Every Pod gets its own IP; Pods reach each other without NAT (across nodes too); nodes and Pods reach each other without NAT.
2. The second container fails with "address in use". They share one network namespace.
3. A Pod IP is real (an interface in the Pod) and changes when the Pod is replaced. A Service IP is virtual and stable; kube-proxy rules translate it into a Pod IP.
4. Node 1 has a route saying "node 2's podCIDR is via node 2's IP"; the packet goes there and node 2 delivers it to the Pod through its veth.
5. The calling Pod's own IP. No NAT.
6. It selects every Pod in the namespace and allows nothing for the listed direction: a default deny.
7. The CNI doesn't enforce NetworkPolicy, or the selectors don't match (a label typo), or the policy is in a different namespace.
8. DNS (port 53 to CoreDNS) is now blocked. Add an egress rule allowing DNS.

</details>

### 🎤 Interview questions

- Explain the Kubernetes networking model. Why does "no NAT between Pods" matter?
- What is a CNI plugin? Name a few and how they differ.
- Walk me through what happens, end to end, when a Pod calls `http://backend.shop`.
- What are the podCIDR and the service CIDR? Why must they not overlap with your company network?
- How would you implement zero-trust networking in a namespace?
- A NetworkPolicy isn't blocking anything. How do you troubleshoot it?
- What's the difference between kube-proxy's iptables and IPVS modes? Why might you replace kube-proxy with eBPF (Cilium)?

---

➡️ **Next:** Day 14: Volumes and persistent storage: keeping data when Pods die.
