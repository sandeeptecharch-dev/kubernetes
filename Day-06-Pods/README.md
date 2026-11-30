# Day 6: Pods 🫛

> Meet the smallest thing Kubernetes can run: the **Pod**. Today you'll create Pods two ways, look inside them, read their logs, run two containers side by side, break Pods on purpose and fix them, and learn why you'll rarely create bare Pods in production.

⏱️ **Time:** about 90 minutes · 💰 **Cost:** free · 🎯 **Level:** beginner

🏠 [Course home](../README.md) · ⬅️ [Day 5: Clusters, nodes and namespaces](../Day-05-clusters-nodes-namespaces/README.md) · 📄 [YAML configuration file](../YAML-Configuration-Kubernetes/)

---

## 1. The Big Picture

### What is a Pod?

A **Pod** is a wrapper around one or more containers. Kubernetes never runs a container directly. It always runs a Pod, and the container lives inside it.

### The flat analogy 🏠

Think of a Pod as a **flat** and containers as the **people living in it**:

| Kubernetes | Flat | What it means |
|---|---|---|
| **Pod** | The flat | One address, one shared space |
| **Container** | A person in the flat | Does the actual work |
| **Pod IP** | The flat's address | Every container in the Pod shares **one IP** |
| **localhost** | Shouting to the next room | Containers in a Pod talk on `localhost` |
| **Volume** | The shared fridge | Containers can share files through a volume |
| **Node** | The building | A Pod runs on exactly **one** node |

Most Pods have **one** container. You put two containers in one Pod only when they must live and die together and share files or network (see Lab 5).

```
                    NODE (worker)
 ┌──────────────────────────────────────────────────┐
 │  POD "web"   IP 10.244.1.5                        │
 │  ┌──────────────────────────────────────────┐     │
 │  │  container: nginx  (port 80)             │     │
 │  └──────────────────────────────────────────┘     │
 │                                                  │
 │  POD "web-sidecar"   IP 10.244.1.6                │
 │  ┌────────────────┐  localhost  ┌──────────────┐  │
 │  │ nginx          │◄──────────► │ content-     │  │
 │  │                │             │ writer       │  │
 │  └───────┬────────┘             └──────┬───────┘  │
 │          └──── shared volume "html" ───┘          │
 └──────────────────────────────────────────────────┘
```

### Why not just run containers?

A Pod adds what a single container doesn't have on its own:

- **One IP and one network** for a group of containers that belong together
- **Shared storage** (volumes) between those containers
- **One unit to schedule**: all containers in a Pod always land on the same node
- **A place for Kubernetes settings**: restart policy, labels, resources, health checks

### What happens when you create a Pod? (Day 2 + Day 3 in action)

```
kubectl apply -f pod-nginx.yaml
   │
   ▼
1. kube-apiserver   checks the YAML and saves the Pod in etcd      → STATUS: Pending
2. kube-scheduler   picks a node for the Pod                       → Pending (node assigned)
3. kubelet          on that node sees "a Pod is assigned to me"
4. container runtime (containerd) pulls the image                  → ContainerCreating
5. container starts                                                → Running
6. kubelet keeps reporting the Pod's status back to the API server
```

### Pod lifecycle: phases

| Phase | Meaning |
|---|---|
| `Pending` | Accepted by Kubernetes, but not running yet (waiting for a node or pulling the image) |
| `Running` | Placed on a node, and at least one container is running |
| `Succeeded` | All containers finished with exit code 0 and won't restart (shown as `Completed`) |
| `Failed` | All containers stopped, and at least one failed |
| `Unknown` | Kubernetes can't reach the node to ask |

> 💡 The `STATUS` column in `kubectl get pods` is friendlier than the phase. It also shows reasons like `ContainerCreating`, `ImagePullBackOff`, `CrashLoopBackOff` and `Completed`.

### Restart policy

| `restartPolicy` | The kubelet restarts the container… | Typical use |
|---|---|---|
| `Always` (default) | …whenever it stops | Web servers, APIs |
| `OnFailure` | …only if it exits with an error | Batch jobs that should retry |
| `Never` | …never | One-time tasks |

### ⚠️ Pods are mortal

- If a **container** crashes, the kubelet restarts it **inside the same Pod** (same name, same IP).
- If the **Pod** is deleted or its **node** dies, a bare Pod is **gone for good**. Nobody recreates it.
- A new Pod gets a **new IP**. Never hard-code a Pod IP.

This is why, in real projects, you don't create Pods yourself. You create a **Deployment** (Day 9), which creates Pods for you and replaces them when they die. Services (Day 10) give them a stable address.

---

## Files in This Folder

```
Day-06-Pods/
├── README.md                  ← you are here
├── pod-nginx.yaml             ← your first Pod (nginx)
├── pod-multi-container.yaml   ← nginx + a sidecar sharing a volume
├── pod-completed.yaml         ← a Pod that runs once and finishes
├── pod-broken-image.yaml      ← break-fix #1: wrong image tag
└── pod-crashloop.yaml         ← break-fix #2: app keeps crashing
```

> 💡 Run every command from this folder: `cd Day-06-Pods`

---

## Labs Overview

| Lab | Topic | Time |
|---|---|---|
| [0](#lab-0-get-a-cluster-ready) | Get a cluster ready | 5 min |
| [1](#lab-1-your-first-pod-the-quick-way) | Your first Pod, the quick way (`kubectl run`) | 10 min |
| [2](#lab-2-write-a-pod-yaml-by-hand) | Write a Pod YAML by hand | 15 min |
| [3](#lab-3-inspect-a-pod) | Inspect a Pod: `get`, `describe`, `-o yaml` | 10 min |
| [4](#lab-4-logs-exec-and-port-forward) | Logs, exec and port-forward | 15 min |
| [5](#lab-5-two-containers-in-one-pod) | Two containers in one Pod | 10 min |
| [6](#lab-6-a-pod-that-finishes) | A Pod that finishes | 5 min |
| [7](#lab-7-break-fix-pods-that-wont-run) | Break-fix: Pods that won't run | 15 min |
| [8](#lab-8-pods-are-mortal) | Pods are mortal | 5 min |
| [9](#lab-9-clean-up) | Clean up | 2 min |

---

## Lab 0: Get a Cluster Ready

```bash
kubectl config current-context
kubectl get nodes
```

✅ You should see your `techudaan` cluster with nodes in `Ready`.

No cluster? Create one (see Day 4):

```bash
kind create cluster --name techudaan
```

---

## Lab 1: Your First Pod, the Quick Way

### Step 1: Create a Pod with one command

```bash
kubectl run quick-nginx --image=nginx:1.27
```

### Step 2: Watch it start

```bash
kubectl get pods -w
```

✅ You'll see `ContainerCreating` → `Running`. Press `Ctrl+C` to stop watching.

### Step 3: Where did it land?

```bash
kubectl get pod quick-nginx -o wide
```

✍️ **Write down:** the Pod's **IP** and the **NODE** it runs on.

### Step 4: Let kubectl write the YAML for you

`kubectl run` is handy, but real projects keep YAML files in Git. Ask kubectl to print the YAML instead of creating anything:

```bash
kubectl run quick-nginx --image=nginx:1.27 --dry-run=client -o yaml
```

✅ Compare it with `pod-nginx.yaml`. Same 3 parts: `metadata`, `spec`, and (empty for now) `status`.

```bash
kubectl delete pod quick-nginx
```

---

## Lab 2: Write a Pod YAML by Hand

Close this README for 5 minutes and try to write `my-pod.yaml` **from memory, without AI**: a Pod named `web` with label `app: web`, running `nginx:1.27` on port 80.

Then compare with the answer:

```yaml
apiVersion: v1          # Pods are in the core API group
kind: Pod
metadata:
  name: web
  labels:
    app: web
    tier: frontend
spec:
  containers:           # a LIST: notice the "-"
    - name: nginx
      image: nginx:1.27
      ports:
        - containerPort: 80
```

Apply the course version:

```bash
kubectl apply -f pod-nginx.yaml
kubectl get pods --show-labels
```

> 💡 Stuck on a field name? Ask the cluster, not Google: `kubectl explain pod.spec.containers`

---

## Lab 3: Inspect a Pod

### Step 1: The quick view

```bash
kubectl get pod web -o wide
```

| Column | Meaning |
|---|---|
| `READY` | Ready containers / total containers (`1/1`) |
| `STATUS` | Phase or reason (`Running`, `Pending`, `CrashLoopBackOff`…) |
| `RESTARTS` | How many times the kubelet restarted a container |
| `IP` | The Pod's IP (shared by all its containers) |
| `NODE` | Where it runs |

### Step 2: The full story

```bash
kubectl describe pod web
```

Read it top to bottom. The most useful parts:

- **Node:** where the scheduler put it
- **Containers → State / Last State / Restart Count**
- **Conditions:** `PodScheduled`, `Initialized`, `ContainersReady`, `Ready`
- **Events** (at the bottom): the timeline of what happened. **This is the first place to look when something is wrong.**

### Step 3: Desired vs actual state, again

```bash
kubectl get pod web -o yaml
```

✅ Scroll down: Kubernetes added a `status:` block with `phase`, `podIP`, `hostIP` and `containerStatuses`. You never wrote any of it. (Remember the YAML lesson: `spec` = desired, `status` = actual.)

Pull out one field:

```bash
kubectl get pod web -o jsonpath='{.status.podIP}{"\n"}'
```

---

## Lab 4: Logs, Exec and Port-Forward

### Step 1: Open the app in your browser

```bash
kubectl port-forward pod/web 8080:80
```

Open http://localhost:8080 and you'll see the nginx welcome page. Leave this running.

### Step 2: Read the logs (in a second terminal)

```bash
kubectl logs web
kubectl logs web -f          # follow live, Ctrl+C to stop
```

Refresh the browser a few times. ✅ Each visit appears as a new log line.

### Step 3: Go inside the container

```bash
kubectl exec -it web -- sh
```

Inside the container:

```sh
hostname                         # the Pod name
cat /etc/os-release              # the image's OS, not your laptop's
echo "<h1>Edited live inside the Pod</h1>" > /usr/share/nginx/html/index.html
exit
```

Refresh the browser. ✅ Your page changed.

### Step 4: Run one command without a shell

```bash
kubectl exec web -- ls /usr/share/nginx/html
```

⚠️ Changes made with `exec` live only as long as this Pod. Delete the Pod and they're gone. That's why you change the **image** or the **YAML**, never a running container.

Stop port-forward with `Ctrl+C`.

---

## Lab 5: Two Containers in One Pod

`pod-multi-container.yaml` runs nginx plus a **sidecar** that rewrites `index.html` every 5 seconds. They share a volume.

```bash
kubectl apply -f pod-multi-container.yaml
kubectl get pod web-sidecar
```

✅ `READY` shows `2/2`: two containers, both ready.

### Step 1: See the shared volume in action

```bash
kubectl port-forward pod/web-sidecar 8081:80
```

In another terminal, run this twice, a few seconds apart:

```bash
curl localhost:8081
```

✅ The time changes. The sidecar writes the file, and nginx serves it.

### Step 2: See the shared network

```bash
kubectl exec web-sidecar -c content-writer -- wget -qO- localhost:80
```

✅ The **content-writer** container reached **nginx** on `localhost`, because both share the Pod's network.

### Step 3: Pick a container with `-c`

```bash
kubectl logs web-sidecar -c nginx
kubectl logs web-sidecar                  # no -c: kubectl uses the default container and tells you
kubectl exec -it web-sidecar -c nginx -- sh
```

> 🌍 Real-world sidecars: log shippers (Fluent Bit), service-mesh proxies (Envoy in Istio), and config reloaders.

---

## Lab 6: A Pod That Finishes

```bash
kubectl apply -f pod-completed.yaml
kubectl get pod hello-once -w
```

✅ `Running` → `Completed`. With `restartPolicy: Never` and exit code 0, the phase is `Succeeded`.

```bash
kubectl logs hello-once
kubectl get pod hello-once -o jsonpath='{.status.phase}{"\n"}'
```

> 🔎 In real projects, one-time tasks run as a **Job**, which creates Pods like this for you and retries them on failure.

---

## Lab 7: Break-Fix: Pods That Won't Run

### Break-fix #1: Wrong image

```bash
kubectl apply -f pod-broken-image.yaml
kubectl get pod broken-image
```

You'll see `ErrImagePull` and then `ImagePullBackOff`.

🕵️ **Investigate:**

```bash
kubectl describe pod broken-image
```

Find the line in **Events** that explains the problem.

🔧 **Fix:** change the image in `pod-broken-image.yaml` to `nginx:1.27`. Then:

```bash
kubectl delete pod broken-image
kubectl apply -f pod-broken-image.yaml
kubectl get pod broken-image
```

### Break-fix #2: App keeps crashing

```bash
kubectl apply -f pod-crashloop.yaml
kubectl get pod crashy -w
```

Wait about a minute. ✅ `RESTARTS` keeps going up and `STATUS` shows `CrashLoopBackOff`.

🕵️ **Investigate:**

```bash
kubectl logs crashy                 # current attempt
kubectl logs crashy --previous      # the attempt that just died
kubectl describe pod crashy         # Last State: Terminated, Exit Code: 1
```

✍️ **Write down:** what error does the app print before it dies?

> 💡 `CrashLoopBackOff` means "the container keeps exiting, so I'm waiting longer between restarts" (10s, 20s, 40s… up to 5 minutes). The fix is almost always in the **logs**, not in Kubernetes.

### Your debug checklist for any broken Pod

```
1. kubectl get pod <name>              → what STATUS?
2. kubectl describe pod <name>         → read the Events
3. kubectl logs <name> [--previous]    → what did the app say?
4. kubectl exec -it <name> -- sh       → look around (if it's running)
```

---

## Lab 8: Pods Are Mortal

### Step 1: Note the IP, then delete the Pod

```bash
kubectl get pod web -o wide
kubectl delete pod web
kubectl get pods
```

✅ `web` is gone. **Nothing brings it back**, because nothing manages it.

### Step 2: Create it again

```bash
kubectl apply -f pod-nginx.yaml
kubectl get pod web -o wide
```

✅ The IP is probably different, and the page you edited in Lab 4 is back to the default.

This is the problem Deployments (Day 9) and Services (Day 10) solve.

---

## Lab 9: Clean Up

```bash
kubectl delete -f .
kubectl get pods
```

✅ No resources found in the default namespace.

---

## 📋 Command Cheat Sheet

| Task | Command |
|---|---|
| Create quickly | `kubectl run <name> --image=<image>` |
| Generate YAML | `kubectl run <name> --image=<image> --dry-run=client -o yaml` |
| Create from file | `kubectl apply -f <file>.yaml` |
| List (with node and IP) | `kubectl get pods -o wide` |
| Watch | `kubectl get pods -w` |
| Show labels | `kubectl get pods --show-labels` |
| Full details + events | `kubectl describe pod <name>` |
| Logs | `kubectl logs <name> [-c <container>] [-f] [--previous]` |
| Shell inside | `kubectl exec -it <name> [-c <container>] -- sh` |
| Open in browser | `kubectl port-forward pod/<name> 8080:80` |
| See full object | `kubectl get pod <name> -o yaml` |
| Field help | `kubectl explain pod.spec.containers` |
| Delete | `kubectl delete pod <name>` or `kubectl delete -f <file>.yaml` |

---

## 🏆 Challenges (Optional)

1. Write a Pod named `redis` running `redis:7` on port `6379` with labels `app: cache` and `env: dev`, **without** looking at any file. Then `kubectl exec` into it and run `redis-cli ping`.
2. Create a Pod in the `dev` namespace (from Day 5) using `-n dev`. Can you see it with `kubectl get pods`? With `kubectl get pods -A`?
3. Change `pod-crashloop.yaml` so it **stops** restarting after the first failure. (Hint: `restartPolicy`.)
4. Find on which node `web-sidecar` runs, then answer: could its two containers ever run on different nodes? Why?

---

## 🧯 Troubleshooting

| You see | Likely cause | Fix |
|---|---|---|
| `Pending` for a long time | No node has room, or no node is `Ready` | `kubectl describe pod` → Events; `kubectl get nodes` |
| `ErrImagePull` / `ImagePullBackOff` | Wrong image name/tag, private registry, or no internet | Check the image name; `docker pull <image>` on your laptop |
| `CrashLoopBackOff` | The app inside starts and exits | `kubectl logs <pod> --previous` |
| `READY 1/2` | One container in the Pod isn't ready | `kubectl describe pod`; `kubectl logs <pod> -c <container>` |
| `error: unable to upgrade connection` on exec | Pod isn't `Running` yet | Wait for `Running`, then retry |
| `The Pod "x" is invalid: spec: Forbidden: pod updates may not change fields other than…` | Most Pod fields can't change after creation | `kubectl delete pod x`, then `kubectl apply` again |
| `port-forward` stops working | The Pod was deleted or restarted | Run `kubectl port-forward` again |

---

## 🧩 Self-Check Quiz

1. What is the smallest unit Kubernetes can schedule: a container or a Pod?
2. Two containers are in the same Pod. How can one reach the other over the network?
3. A container in a bare Pod crashes. What happens? What if the whole Pod is deleted?
4. What's the default `restartPolicy`?
5. Which command shows the logs of a container that already crashed?
6. Your Pod shows `ImagePullBackOff`. Which command do you run first, and what part of its output do you read?
7. A Pod runs `echo hi` with `restartPolicy: Never`. What `STATUS` does it end with?
8. Why don't we create bare Pods in production?

<details>
<summary>Answers</summary>

1. A Pod.
2. On `localhost`, because containers in a Pod share one network and one IP.
3. The kubelet restarts the container in the same Pod (`RESTARTS` goes up). If the Pod is deleted, it's gone. Nothing recreates a bare Pod.
4. `Always`.
5. `kubectl logs <pod> --previous`.
6. `kubectl describe pod <pod>`, then read the **Events** at the bottom.
7. `Completed` (phase `Succeeded`).
8. Nobody replaces them if they die, and their IP changes when recreated. Deployments and Services solve this.

</details>

---

## 🎤 Interview Questions

- What is a Pod, and why doesn't Kubernetes schedule containers directly?
- When would you put two containers in one Pod? Give a real example.
- Explain `CrashLoopBackOff`. How do you debug it?
- Walk me through what happens after `kubectl apply -f pod.yaml`, component by component.
- What's the difference between a container restart and a Pod being recreated?

---

➡️ **Next:** Day 7, YAML manifests: write, apply, change and delete resources the way real teams do.
