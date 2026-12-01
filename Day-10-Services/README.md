# Day 10: Services 🔌

> Pods come and go. Every new Pod gets a **new IP address**. So how does your frontend find the backend, and how do users find your app? With a **Service**: one stable name and one stable address in front of a changing group of Pods.

⏱️ **Time:** about 2 hours · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** beginner

🏠 [Course home](../README.md) · ⬅️ [Day 9: Deployments](../module-09-deployments/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: Pod IPs keep changing](#1-the-problem-pod-ips-keep-changing)
2. [What is a Service?](#2-what-is-a-service)
3. [Anatomy of a Service](#3-anatomy-of-a-service)
4. [The four ports: containerPort, targetPort, port, nodePort](#4-the-four-ports-containerport-targetport-port-nodeport)
5. [How a Service finds Pods: selectors and EndpointSlices](#5-how-a-service-finds-pods-selectors-and-endpointslices)
6. [How traffic actually flows](#6-how-traffic-actually-flows)
7. [Service DNS names](#7-service-dns-names)
8. [Service types](#8-service-types)
9. [Hands-on labs](#9-hands-on-labs)
10. [Break and fix](#10-break-and-fix)
11. [Debugging a Service: the checklist](#11-debugging-a-service-the-checklist)
12. [Commands cheat sheet](#12-commands-cheat-sheet)
13. [Quiz and interview questions](#13-quiz-and-interview-questions)

---

## Files in This Folder

```
module-10-services/
├── README.md                          ← you are here
├── kind-configs/
│   └── kind-services.yaml             ← optional cluster that maps NodePort 30080 to your laptop
├── manifests/
│   ├── 00-namespace.yaml              ← namespace "day10" for all labs
│   ├── 01-backend.yaml                ← 3 nginx Pods that reply with their own name
│   ├── 02-clusterip-service.yaml      ← ClusterIP: stable name inside the cluster
│   ├── 03-nodeport-service.yaml       ← NodePort: open a port on every node
│   ├── 04-loadbalancer-service.yaml   ← LoadBalancer: a cloud load balancer
│   ├── 05-headless-service.yaml       ← headless: DNS returns every Pod IP
│   ├── 06-externalname-service.yaml   ← ExternalName: a DNS alias to outside
│   └── 07-client.yaml                 ← a curl Pod to test from inside the cluster
├── broken/                            ← 4 broken Services to debug (section 10)
│   ├── 01-selector-typo.yaml
│   ├── 02-wrong-targetport.yaml
│   ├── 03-nodeport-range.yaml
│   └── 04-wrong-namespace.yaml
└── scripts/
    ├── lb-test.sh                     ← sends N requests, counts which Pod answered
    └── endpoints-watch.sh             ← live view: Service, EndpointSlices, Pods
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-10-services`

---

## 1. The Problem: Pod IPs Keep Changing

You have a frontend and 3 backend Pods:

```
frontend  ──▶  10.244.1.5   backend-abc   ✅
               10.244.2.7   backend-def   ✅
               10.244.1.9   backend-xyz   ✅
```

Then real life happens:

- A node dies. Its Pod is recreated on another node with a **new IP**.
- You release v2 (Day 9). **Every** Pod is replaced, so **every** IP changes.
- Traffic grows and you scale to 10. Now there are 7 more IPs to know about.

If the frontend hard-codes Pod IPs, it breaks every time. 😱

What you need:

- **One stable address** that never changes
- That **automatically** knows the current healthy Pods
- And **spreads** requests across them

That's a Service.

---

## 2. What Is a Service?

A **Service** gives a group of Pods one stable **name**, one stable **virtual IP** (the ClusterIP) and one **port**. Requests to it are spread across the matching Pods that are **ready**.

### ☎️ Think of a customer care number

You call **1800-XXX-XXXX**. You don't know (or care) which agent picks up, which city they sit in, or whether someone joined today or left yesterday. The number never changes, and the call goes to someone who's **available**.

| Customer care | Kubernetes |
|---|---|
| The toll-free number | Service name + ClusterIP |
| Agents on shift | Pods with matching labels |
| "Only available agents get calls" | only **ready** Pods get traffic |
| The phone system routing your call | kube-proxy rules on every node |
| Directory: "Call Billing" | DNS: `billing.shop.svc.cluster.local` |

---

## 3. Anatomy of a Service

Open [`manifests/02-clusterip-service.yaml`](manifests/02-clusterip-service.yaml):

```yaml
apiVersion: v1
kind: Service
metadata:
  name: backend              # becomes the DNS name
  namespace: day10
spec:
  type: ClusterIP            # default
  selector:                  # WHICH Pods: every ready Pod with app=backend
    app: backend
  ports:
    - name: http
      port: 80               # the port clients call
      targetPort: http       # the port on the Pod (by name or number)
```

| Field | Question it answers |
|---|---|
| `metadata.name` | What do clients call? (also the DNS name) |
| `spec.type` | Who can reach it? (inside only, every node, the internet) |
| `spec.selector` | Which Pods get the traffic? |
| `spec.ports` | Which port do clients call, and which Pod port does it go to? |

Notice what's **not** there: no Pod names, no IPs. Just a label selector, the same idea as Day 8.

---

## 4. The Four Ports: containerPort, targetPort, port, nodePort

This confuses everyone at first. Follow one request:

```
 your laptop                   any node                  Service               Pod
─────────────   ──────▶   ─────────────────   ──────▶   ─────────   ──────▶   ──────────────
                          <node-IP>:30080                 :80                  :80 (nginx)
                          ── nodePort ──                ── port ──             ── targetPort ──
                                                                               = containerPort
```

| Port | Where it lives | Set in |
|---|---|---|
| `containerPort` | the app's port inside the Pod | Pod / Deployment (mostly documentation) |
| `targetPort` | where the Service sends traffic on the Pod | Service. Must match what the app listens on |
| `port` | what clients call on the Service | Service |
| `nodePort` | opened on **every node** (NodePort/LoadBalancer only) | Service. Range **30000–32767** |

> 💡 **Use named ports.** The backend names its port `http`, and the Service uses `targetPort: http`. If the app moves from port 80 to 8080 one day, you change the Deployment only, and the Service keeps working.

> 💡 If you leave out `targetPort`, it defaults to the same value as `port`.

---

## 5. How a Service Finds Pods: Selectors and EndpointSlices

The Service doesn't send traffic to Pods directly. Behind the scenes:

```
Service "backend"  (selector: app=backend)
     │
     │  the EndpointSlice controller watches Pods with app=backend
     ▼
EndpointSlice "backend-x7k2p"
     10.244.1.5   ready ✅
     10.244.2.7   ready ✅
     10.244.1.9   ready ❌   ← failing its readiness probe: gets NO traffic
```

- A Pod is added when it **matches the selector** and is in the same namespace.
- It only receives traffic while it's **ready** (the readiness probe from Day 9).
- When a Pod dies or a rollout replaces it, the list updates within seconds.

See it yourself:

```bash
kubectl get endpointslices -l kubernetes.io/service-name=backend
```

> 🔑 **The #1 Service bug:** the selector doesn't match the Pods' labels. There is **no error**. The Service just has an empty EndpointSlice and traffic goes nowhere. Always check endpoints first.

> 📝 You'll also see `kubectl get endpoints` in older tutorials. The `Endpoints` API is the old version of EndpointSlices and newer clusters show a deprecation warning. Use EndpointSlices.

---

## 6. How Traffic Actually Flows

A ClusterIP is **virtual**: no Pod and no network card has it. Here's what really happens (remember kube-proxy from Day 3):

```
1. client Pod calls http://backend
2. CoreDNS answers: backend = 10.96.45.12 (the ClusterIP)
3. the packet leaves the client for 10.96.45.12:80
4. kube-proxy's rules on that node rewrite it to one ready Pod, e.g. 10.244.2.7:80
5. the CNI network delivers it to that Pod, even on another node
```

| Component (Day 3) | Its job for Services |
|---|---|
| **CoreDNS** | Turns `backend` into the ClusterIP |
| **EndpointSlice controller** (kube-controller-manager) | Keeps the list of ready Pod IPs |
| **kube-proxy** | Programs every node to translate ClusterIP → a Pod IP |
| **CNI plugin** | Carries the packet to the Pod, on any node |

> ⚖️ kube-proxy (in its default iptables mode) picks a backend **per connection**, roughly at random. It's not strict round-robin, and a client that keeps one connection open stays on one Pod.

---

## 7. Service DNS Names

Every Service gets a DNS name:

```
<service>.<namespace>.svc.cluster.local
 backend . day10     .svc.cluster.local
```

| From where | Use |
|---|---|
| A Pod in the **same** namespace | `http://backend` |
| A Pod in **another** namespace | `http://backend.day10` |
| Anywhere, fully written out | `http://backend.day10.svc.cluster.local` |

The short name works only in the same namespace because each Pod's DNS search path starts with its own namespace. That trips up a lot of people ([Broken #4](#10-break-and-fix)).

---

## 8. Service Types

| Type | Reachable from | How | Typical use |
|---|---|---|---|
| **ClusterIP** (default) | Inside the cluster only | Virtual IP + DNS name | App-to-app traffic: frontend → backend → database |
| **NodePort** | Outside, via `<any-node-IP>:<30000-32767>` | Opens the port on every node, then ClusterIP | Labs, demos, on-prem setups with your own load balancer |
| **LoadBalancer** | The internet (or your network) | The cloud creates a load balancer → NodePort → Pods | Exposing an app on EKS / AKS / GKE |
| **ExternalName** | Inside the cluster | DNS alias (CNAME) to an outside name. No Pods, no proxy | Pointing at an external database or API |
| **Headless** (`clusterIP: None`) | Inside the cluster | No virtual IP. DNS returns every Pod IP | Databases, StatefulSets, clients that pick their own Pod |

They build on each other:

```
LoadBalancer  =  cloud load balancer  +  NodePort  +  ClusterIP
NodePort      =  port on every node   +  ClusterIP
ClusterIP     =  virtual IP + DNS name
```

> 💡 In production you rarely create one LoadBalancer per app (each one costs money). You usually put an **Ingress** or **Gateway** in front of many ClusterIP Services. That's a later day.

---

## 9. Hands-on Labs

### Before you start

Any cluster from [Day 4](../module-04-kind-kubectl/README.md) works for every lab except "open it in your browser" in Lab 4. For that one, you can create this module's cluster:

```bash
kind create cluster --name techudaan-svc --config kind-configs/kind-services.yaml   # optional
```

Then:

```bash
kubectl apply -f manifests/00-namespace.yaml
kubectl config set-context --current --namespace=day10   # so you can skip -n day10
kubectl apply -f manifests/01-backend.yaml -f manifests/07-client.yaml
kubectl rollout status deployment/backend
kubectl get pods -o wide
```

✅ **Expected:** 3 `backend-...` Pods with **different IPs**, plus the `client` Pod.

> 💡 Keep a second terminal running `bash scripts/endpoints-watch.sh` from Lab 2 onward.

---

### Lab 1: Feel the problem

Call one Pod directly by its IP:

```bash
IP=$(kubectl get pods -l app=backend -o jsonpath='{.items[0].status.podIP}')
kubectl exec client -- curl -s http://$IP
```

✅ **Expected:** `Hello from backend-...`

Now delete that Pod and try the same IP again:

```bash
kubectl delete pod $(kubectl get pods -l app=backend -o jsonpath='{.items[0].metadata.name}')
kubectl exec client -- curl -s -m 3 http://$IP || echo "❌ that IP is gone"
kubectl get pods -o wide
```

✅ **Expected:** the request fails. The Deployment replaced the Pod, but with a **new IP**. Anything that saved the old IP is now broken.

---

### Lab 2: Create a ClusterIP Service

```bash
kubectl apply -f manifests/02-clusterip-service.yaml
kubectl get svc backend
kubectl describe svc backend
kubectl get endpointslices -l kubernetes.io/service-name=backend
```

✅ **Expected:** a `CLUSTER-IP` like `10.96.x.x`, and an EndpointSlice listing the **3 Pod IPs**.

Call it by name:

```bash
kubectl exec client -- curl -s http://backend
kubectl exec client -- curl -s http://backend.day10.svc.cluster.local
```

✅ **Expected:** `Hello from backend-...` both times. The name never changes, whatever happens to the Pods.

---

### Lab 3: Watch the load balancing

```bash
bash scripts/lb-test.sh 30
```

✅ **Expected:** something like:

```
     12 Hello from backend-7c9f4d8b2-x2k9p
     10 Hello from backend-7c9f4d8b2-m4n7q
      8 Hello from backend-7c9f4d8b2-z8w1r
```

Not perfectly equal (it's random per connection), but all 3 Pods take traffic.

Scale and test again:

```bash
kubectl scale deployment/backend --replicas=5
kubectl rollout status deployment/backend
bash scripts/lb-test.sh 50
```

✅ **Expected:** **5** different Pods answer. You didn't touch the Service at all. 🎉

---

### Lab 4: NodePort: reach the app from outside

```bash
kubectl apply -f manifests/03-nodeport-service.yaml
kubectl get svc backend-nodeport
# TYPE       CLUSTER-IP     PORT(S)
# NodePort   10.96.x.x      80:30080/TCP
```

`80:30080` means: Service port 80, and port **30080 on every node**.

**On any cluster:** call a node's IP from inside:

```bash
kubectl get nodes -o wide        # note the INTERNAL-IP values
NODE_IP=$(kubectl get nodes -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
kubectl exec client -- curl -s http://$NODE_IP:30080
```

Try a different node's IP too. It works on **every** node, even one with no backend Pod.

**On the `techudaan-svc` cluster:** open **http://localhost:30080** in your browser and refresh a few times. 🎉

---

### Lab 5: LoadBalancer (and why it's pending on kind)

```bash
kubectl apply -f manifests/04-loadbalancer-service.yaml
kubectl get svc backend-lb
```

✅ **Expected on kind:** `EXTERNAL-IP <pending>`, forever. There's no cloud to create a load balancer. Look at what you **did** get:

```bash
kubectl get svc backend-lb -o jsonpath='{.spec.clusterIP}{"  nodePort: "}{.spec.ports[0].nodePort}{"\n"}'
```

A LoadBalancer Service is a NodePort Service plus a cloud request. On EKS, AKS or GKE ([cluster-setup](../cluster-setup/)), the same file gives you a public IP within a minute or two.

> 💰 **On a cloud cluster, delete it when done** (`kubectl delete svc backend-lb`). Cloud load balancers are billed by the hour.

---

### Lab 6: DNS from the inside

```bash
kubectl run dns --rm -it --restart=Never --image=busybox:1.36 -- nslookup backend.day10.svc.cluster.local
```

✅ **Expected:** one address: the **ClusterIP**.

Now the headless version:

```bash
kubectl apply -f manifests/05-headless-service.yaml
kubectl run dns --rm -it --restart=Never --image=busybox:1.36 -- nslookup backend-headless.day10.svc.cluster.local
```

✅ **Expected:** **one address per ready Pod**, and no ClusterIP. The client gets the whole list and chooses.

And the ExternalName alias:

```bash
kubectl apply -f manifests/06-externalname-service.yaml
kubectl run dns --rm -it --restart=Never --image=busybox:1.36 -- nslookup payments-api.day10.svc.cluster.local
```

✅ **Expected:** `payments-api` is a CNAME for `example.com`.

---

### Lab 7: Only ready Pods get traffic

Make one Pod fail its readiness probe by deleting the page it serves:

```bash
POD=$(kubectl get pods -l app=backend -o jsonpath='{.items[0].metadata.name}')
kubectl exec $POD -- rm /usr/share/nginx/html/index.html
kubectl get pods -l app=backend                   # that Pod: READY 0/1, still Running
bash scripts/lb-test.sh 30
```

✅ **Expected:** that Pod **disappears from the results**, and the EndpointSlice marks it not ready (watch `endpoints-watch.sh`). It's still running; it just gets no traffic.

Bring it back:

```bash
kubectl exec $POD -- sh -c 'echo "Hello from $(hostname)" > /usr/share/nginx/html/index.html'
```

✅ **Expected:** within a few seconds it's `1/1` and back in the results.

---

### Lab 8: Zero downtime, now with a Service

This is how Day 9's rolling update actually reaches users. In a second terminal:

```bash
kubectl exec client -- sh -c 'while true; do curl -s -m 2 http://backend || echo DOWN; sleep 0.3; done'
```

In the first terminal:

```bash
kubectl set image deployment/backend nginx=nginx:1.28-alpine
kubectl rollout status deployment/backend
```

✅ **Expected:** Pod names in the answers change as new Pods arrive, and no `DOWN` lines. The Service only sends traffic to ready Pods, and the Deployment never removes an old Pod until a new one is ready. Press `Ctrl+C` to stop the loop.

---

### Lab 9: Session affinity (sticky sessions)

```bash
kubectl patch svc backend -p '{"spec":{"sessionAffinity":"ClientIP"}}'
bash scripts/lb-test.sh 20
```

✅ **Expected:** all 20 requests go to **one** Pod: the same client IP always gets the same Pod.

```bash
kubectl patch svc backend -p '{"spec":{"sessionAffinity":"None"}}'
```

🤔 **Think:** why is sticky routing usually a sign the app should store sessions somewhere shared (like Redis) instead?

---

### Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace day10 day10-frontend --ignore-not-found
kind delete cluster --name techudaan-svc     # only if you created it
```

---

## 10. Break and Fix

Set up first:

```bash
kubectl apply -f manifests/00-namespace.yaml -f manifests/01-backend.yaml -f manifests/07-client.yaml
kubectl rollout status deployment/backend -n day10
```

| # | File | Symptom |
|---|---|---|
| 1 | `01-selector-typo.yaml` | `apply` works. `curl http://orders` from the client fails. No error anywhere |
| 2 | `02-wrong-targetport.yaml` | The Service **has** endpoints, but `curl http://cart` says connection refused |
| 3 | `03-nodeport-range.yaml` | `apply` fails with an error |
| 4 | `04-wrong-namespace.yaml` | `kubectl logs frontend -n day10-frontend` says `Could not resolve host: backend` |

Test with: `kubectl exec client -n day10 -- curl -sS -m 3 http://<service-name>`

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 Selector typo.** The selector says `app: backned`.

```bash
kubectl get endpointslices -n day10 -l kubernetes.io/service-name=orders   # no addresses
kubectl get pods -n day10 --show-labels                                     # Pods say app=backend
```

No Pod matches, so the endpoint list is empty and there is **no error**. Fix the selector to `app: backend` and apply. Endpoints appear immediately.

**#2 Wrong targetPort.** The selector is right, so endpoints exist, but traffic goes to port `8080` on the Pods, and nginx listens on `80`. Set `targetPort: http` (or `80`). Lesson: endpoints existing doesn't prove the **port** is right.

**#3 NodePort out of range.** Error: `provided port is not in the valid range. The range of valid ports is 30000-32767`. Use a port in that range, or leave `nodePort` out and let Kubernetes pick one. To serve users on port 80/443, put a LoadBalancer or Ingress in front, not a low NodePort.

**#4 Wrong namespace.** The short name `backend` only works inside `day10`. From `day10-frontend` it looks for `backend.day10-frontend.svc.cluster.local`, which doesn't exist. Change the URL to `http://backend.day10` (or the full `backend.day10.svc.cluster.local`) and recreate the Pod:

```bash
kubectl delete -f broken/04-wrong-namespace.yaml
# edit the URL, then:
kubectl apply -f broken/04-wrong-namespace.yaml
kubectl logs -f frontend -n day10-frontend
```

</details>

---

## 11. Debugging a Service: the Checklist

When "the Service doesn't work", go top to bottom:

| # | Check | Command | If it fails |
|---|---|---|---|
| 1 | Does the Service exist, in the right namespace? | `kubectl get svc -A \| grep <name>` | Create it, or fix the namespace |
| 2 | Does DNS resolve? | `kubectl run dns --rm -it --image=busybox:1.36 --restart=Never -- nslookup <name>.<ns>.svc.cluster.local` | Name or namespace is wrong; check CoreDNS |
| 3 | Does it have endpoints? | `kubectl get endpointslices -l kubernetes.io/service-name=<name>` | Selector doesn't match Pod labels |
| 4 | Are those Pods ready? | `kubectl get pods -l <selector>` | Readiness probe failing: `kubectl describe pod` |
| 5 | Does the Pod answer directly? | `kubectl exec client -- curl http://<pod-ip>:<targetPort>` | App problem, or `targetPort` is wrong |
| 6 | Does the Service answer? | `kubectl exec client -- curl http://<name>:<port>` | `port` is wrong, or a NetworkPolicy blocks it |

Ninety percent of Service problems are step 3 or step 5.

---

## 12. Commands Cheat Sheet

| Task | Command |
|---|---|
| List Services | `kubectl get svc` |
| Details (selector, ports, endpoints) | `kubectl describe svc <name>` |
| Which Pods it sends to | `kubectl get endpointslices -l kubernetes.io/service-name=<name>` |
| Quick Service for a Deployment | `kubectl expose deployment backend --port=80 --target-port=http` |
| Quick NodePort | `kubectl expose deployment backend --type=NodePort --port=80` |
| Test from inside | `kubectl exec client -- curl -s http://<name>` |
| DNS lookup | `kubectl run dns --rm -it --image=busybox:1.36 --restart=Never -- nslookup <name>.<ns>.svc.cluster.local` |
| Reach it from your laptop (no NodePort) | `kubectl port-forward svc/backend 8080:80` then open `http://localhost:8080` |
| Field docs | `kubectl explain service.spec.ports` |

> 💡 `kubectl port-forward svc/...` picks **one** Pod and sticks to it. It's great for debugging, but it doesn't show load balancing.

---

## 13. Quiz and Interview Questions

### Self-check quiz

1. Why can't clients just use Pod IPs?
2. What's the difference between `port`, `targetPort` and `nodePort`?
3. A Service's selector has a typo. What error do you get?
4. A Pod is `Running` but `0/1` ready. Does the Service send it traffic?
5. A Pod in namespace `web` calls `http://api`, but the `api` Service is in namespace `backend`. What happens, and what's the fix?
6. What's the valid NodePort range?
7. Why is a LoadBalancer Service stuck at `<pending>` on kind?
8. What does a headless Service return from DNS?

<details>
<summary>Answers</summary>

1. Pod IPs change every time a Pod is recreated, rescheduled or replaced in a rollout.
2. `port` is what clients call on the Service; `targetPort` is the port on the Pod; `nodePort` is opened on every node (30000–32767).
3. None. The Service gets no endpoints and traffic silently goes nowhere.
4. No. Only ready Pods are used.
5. DNS fails: `api` resolves to `api.web.svc.cluster.local`. Use `http://api.backend`.
6. 30000–32767 (the default).
7. kind has no cloud provider to create a load balancer. You still get a ClusterIP and a NodePort.
8. The IP of every ready Pod, instead of one ClusterIP.

</details>

### 🎤 Interview questions

- What is a Kubernetes Service and why do we need it?
- Explain ClusterIP, NodePort and LoadBalancer. When would you use each?
- Walk me through what happens when a Pod calls `http://backend`. Which components are involved?
- A Service returns connection refused. How do you debug it?
- How does a Service know which Pods to send traffic to? What happens during a rolling update?
- What is a headless Service, and when would you use one?
- Why don't most teams create a LoadBalancer Service for every app?

---

➡️ **Next:** Day 11: ConfigMaps and Secrets: configuring your app without rebuilding the image.
