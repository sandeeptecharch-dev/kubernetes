# Day 7: YAML Manifests 📄

> In Kubernetes, you don't tell the cluster **how** to do things. You tell it **what** you want, in a YAML file called a **manifest**, and Kubernetes figures out the rest. Today you learn to read, write, validate and debug manifests with confidence.

⏱️ **Time:** about 90 minutes · 💰 **Cost:** free · 🎯 **Level:** beginner

🏠 [Course home](../README.md) · ⬅️ [Day 5: Clusters, Nodes & Namespaces](../module-05-clusters-nodes-namespaces/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [What is a manifest?](#1-what-is-a-manifest)
2. [YAML in 5 minutes](#2-yaml-in-5-minutes)
3. [The anatomy of every manifest](#3-the-anatomy-of-every-manifest)
4. [apiVersion and kind: what is it?](#4-apiversion-and-kind-what-is-it)
5. [metadata: who is it?](#5-metadata-who-is-it)
6. [spec: what do I want?](#6-spec-what-do-i-want)
7. [status: what is actually happening?](#7-status-what-is-actually-happening)
8. [Labels and selectors: how objects find each other](#8-labels-and-selectors-how-objects-find-each-other)
9. [The manifest workflow](#9-the-manifest-workflow)
10. [Hands-on labs](#10-hands-on-labs)
11. [Quiz and interview questions](#11-quiz-and-interview-questions)

---

## Files in This Folder

```
module-07-yaml-manifests/
├── README.md                        ← you are here
├── yaml-basics/
│   └── basics.yaml                  ← YAML syntax cheat sheet (not a K8s object)
├── manifests/                       ← working examples
│   ├── 01-pod.yaml                  ← a single Pod, every line explained
│   ├── 02-nginx-deployment.yaml     ← Deployment (2 replicas)
│   ├── 03-nginx-service.yaml        ← Service for the nginx Pods
│   └── 04-all-in-one.yaml           ← Namespace + Deployment + Service in one file
├── broken/                          ← 5 broken manifests to debug (Lab 6)
│   ├── 01-tab-indent.yaml
│   ├── 02-wrong-indent.yaml
│   ├── 03-wrong-apiversion.yaml
│   ├── 04-selector-mismatch.yaml
│   └── 05-service-no-endpoints.yaml
└── scripts/
    └── validate.sh                  ← checks manifests without creating anything
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-07-yaml-manifests`

---

## 1. What Is a Manifest?

A **manifest** is a file that describes a Kubernetes object: a Pod, a Deployment, a Service, and so on.

| | **Imperative** (commands) | **Declarative** (manifests) |
|---|---|---|
| Example | `kubectl create deployment web --image=nginx` | `kubectl apply -f web.yaml` |
| You say | "Do this, now" | "This is how it should **be**" |
| Repeatable? | You must remember the commands | The file **is** the record |
| Reviewable? | No | Yes: in Git, with pull requests |
| Used in real jobs? | For quick tests | ✅ **Always**, for everything that matters |

### 🌡️ Think of an AC thermostat

You set **24°C** (what you want). The room is **28°C** (what's real). The AC keeps working until the two match. You never tell it *how* to cool the room.

A manifest is your thermostat setting. Kubernetes is the AC.

---

## 2. YAML in 5 Minutes

YAML is just a readable way to write nested data. Open [`yaml-basics/basics.yaml`](yaml-basics/basics.yaml) for a commented cheat sheet. The rules that matter most:

| Rule | Example | Mistake to avoid |
|---|---|---|
| `key: value` needs a **space** after `:` | `name: nginx` | `name:nginx` ❌ |
| Nesting = **indentation** | `metadata:` then `  name: x` | Mixing 2 and 4 spaces at the same level |
| **Spaces only, never tabs** | 2 spaces per level | A tab, even one, breaks the file ❌ |
| Lists start with `- ` | `- containerPort: 80` | `-containerPort: 80` ❌ |
| One `-` = one list item | Each container starts with `- name:` | Forgetting the `-` on a second container |
| Quote values that look like numbers/booleans | `version: "1.10"`, `enabled: "yes"` | `1.10` becomes `1.1`; `yes` can become `true` |
| `---` separates documents in one file | Deployment `---` Service | |
| `#` starts a comment | `# explain this line` | |

### The pattern you'll see everywhere: a list of maps

```yaml
containers:              # a list...
  - name: web            # ...item 1 starts with "-"
    image: nginx:1.27    #    same indentation as "name" = same item
    ports:
      - containerPort: 80
  - name: sidecar        # ...item 2 starts with another "-"
    image: busybox:1.36
```

> 💡 Use an editor that shows whitespace (VS Code + the **YAML** extension by Red Hat). It highlights tabs and indentation errors as you type.

---

## 3. The Anatomy of Every Manifest

Every Kubernetes manifest has the same shape:

```yaml
apiVersion: apps/v1          # ┐ 0. WHAT is it?  (type + API version)
kind: Deployment             # ┘
metadata:                    # ┐ 1. WHO is it?   (name, labels)
  name: nginx-deployment     # │
  labels:                    # │
    app: nginx               # ┘
spec:                        # ┐ 2. What do I WANT?  (desired state)
  replicas: 2                # ┘
# status:                    # ┐ 3. What is ACTUALLY happening?
#   readyReplicas: 2         # ┘    (Kubernetes adds this; never write it)
```

| Part | Who writes it | Question it answers |
|---|---|---|
| `apiVersion` + `kind` | **You** | What type of object is this? |
| `metadata` | **You** (Kubernetes adds some fields) | Who is it? Name, namespace, labels |
| `spec` | **You** | What do I want? (desired state) |
| `status` | **Kubernetes only** | What is really happening? (actual state) |

---

## 4. apiVersion and kind: What Is It?

`kind` is the object type. `apiVersion` is the API **group/version** that type lives in. They must match.

| kind | apiVersion |
|---|---|
| Pod, Service, Namespace, ConfigMap, Secret | `v1` (the "core" group) |
| Deployment, ReplicaSet, DaemonSet, StatefulSet | `apps/v1` |
| Job, CronJob | `batch/v1` |
| Ingress, NetworkPolicy | `networking.k8s.io/v1` |
| HorizontalPodAutoscaler | `autoscaling/v2` |

**Don't memorise. Look it up:**

```bash
kubectl api-resources | grep -iE "^NAME|deployment|pods |services "
kubectl explain deployment | head -5
```

`kubectl api-resources` shows each kind with its `APIVERSION`. `kubectl explain` shows the group and version at the top.

---

## 5. metadata: Who Is It?

```yaml
metadata:
  name: nginx-deployment        # required; unique per kind per namespace
  namespace: shop               # optional; defaults to your current namespace
  labels:                       # for SELECTING: Services, Deployments use these
    app: nginx
    tier: frontend
  annotations:                  # for INFORMATION: tools and humans read these
    techudaan.in/owner: "team-web"
```

| Field | Rules / purpose |
|---|---|
| `name` | Lowercase letters, digits and `-`; starts and ends with a letter or digit |
| `namespace` | Leave it out to use `-n` or your current namespace; set it to pin the object |
| `labels` | Short key/value tags. **Used to find and group objects** |
| `annotations` | Longer notes, build info, tool settings. **Never used for selecting** |

---

## 6. spec: What Do I Want?

The fields in `spec` depend on the `kind`.

### A Pod spec

```yaml
spec:
  containers:
    - name: nginx
      image: nginx:1.27
      ports:
        - containerPort: 80
      resources:
        requests: { cpu: 50m, memory: 64Mi }
        limits:   { cpu: 200m, memory: 128Mi }
```

### A Deployment spec: a Pod spec nested inside

A Deployment contains a **template**, the recipe for its Pods. Think of Russian dolls:

```
Deployment
└── spec
    ├── replicas: 2
    ├── selector  (which Pods are mine?)
    └── template  ← a whole Pod, minus apiVersion/kind
        ├── metadata.labels
        └── spec
            └── containers
                └── - name, image, ports, resources
```

See it in full: [`manifests/02-nginx-deployment.yaml`](manifests/02-nginx-deployment.yaml).

### A Service spec

```yaml
spec:
  selector:
    app: nginx          # send traffic to Pods with this label
  ports:
    - port: 80          # the Service's port
      targetPort: 80    # the container's port
```

### Discover any field yourself

```bash
kubectl explain pod.spec.containers
kubectl explain deployment.spec.strategy
kubectl explain service.spec.ports --recursive | head -20
```

---

## 7. status: What Is Actually Happening?

You **never** write `status`. Kubernetes fills it in and keeps it up to date (it's stored in etcd).

### The reconciliation loop 🔁

```
   spec (desired):  2 Pods ──┐
                             ├──► controller compares ──► gap? ──► create / delete Pods
   status (actual): 1 Pod ───┘                                       │
        ▲                                                            │
        └────────────────── status updated ◄─────────────────────────┘
```

One Pod crashes → actual (1) ≠ desired (2) → a controller starts a new Pod → actual = desired ✅. That's **self-healing**: you restarted nothing; you only described what you wanted.

---

## 8. Labels and Selectors: How Objects Find Each Other

Labels are the "glue" of Kubernetes. Two connections must match **exactly**:

```
 Deployment                                Service
 ┌──────────────────────────────┐          ┌───────────────────────┐
 │ selector.matchLabels:        │          │ selector:             │
 │   app: nginx  ───────────┐   │          │   app: nginx ─────┐   │
 │ template.metadata.labels:│   │          └───────────────────┼───┘
 │   app: nginx  ◄──────────┘ ①│                              │ ②
 └──────────────┬───────────────┘                              │
                │ creates                                      │ finds
                ▼                                              ▼
        Pods with label app: nginx  ◄──────────────────────────┘
```

| Connection | If it doesn't match… |
|---|---|
| ① Deployment `selector` ↔ its own `template` labels | The API server **rejects** the Deployment (you get an error) |
| ② Service `selector` ↔ Pod labels | **No error at all**, but the Service has no endpoints and traffic goes nowhere 😱 |

> 💡 Connection ② is one of the most common real-world bugs. You'll create it on purpose in Lab 6.

---

## 9. The Manifest Workflow

```
 write / generate ──► validate ──► preview ──► apply ──► inspect ──► edit file ──► (repeat)
   (editor or         (dry-run)    (diff)      (apply)   (get, describe)
   --dry-run -o yaml)
```

| Step | Command |
|---|---|
| Generate a starter file | `kubectl create deployment web --image=nginx --dry-run=client -o yaml > web.yaml` |
| Validate (no changes made) | `kubectl apply --dry-run=server -f web.yaml` |
| Preview changes | `kubectl diff -f web.yaml` |
| Apply (create or update) | `kubectl apply -f web.yaml` |
| Apply a whole folder | `kubectl apply -f manifests/` |
| See the live object | `kubectl get deployment web -o yaml` |
| Delete what a file created | `kubectl delete -f web.yaml` |

> 💡 **Pro tip:** keep manifests in **Git**, next to your code. That's **Infrastructure as Code**, and the first step towards **GitOps** (where a tool like Argo CD applies Git changes to the cluster for you).

---

## 10. Hands-On Labs

**Setup:** a running kind cluster (see [Day 4](../module-04-kind-kubectl/README.md)).

```bash
kind create cluster --name techudaan 2>/dev/null || true
kubectl config use-context kind-techudaan
```

### Lab 1: Read YAML Like a Pro (5 min)

```bash
cat yaml-basics/basics.yaml
```

✍️ Answer without running anything:
1. In section 4, how many containers are defined? How do you know?
2. Why is `version: "1.10"` in quotes?
3. Which multi-line style keeps line breaks: `|` or `>`?

### Lab 2: Your First Manifest, a Pod (10 min)

```bash
cat manifests/01-pod.yaml
kubectl apply -f manifests/01-pod.yaml
kubectl get pod hello-pod -o wide
```

Now look at the **live** object and compare it with your file:

```bash
kubectl get pod hello-pod -o yaml
```

✅ Find these things Kubernetes **added** that you never wrote:
- `metadata.uid`, `metadata.creationTimestamp`
- default fields in `spec` (e.g. `restartPolicy: Always`, `dnsPolicy`)
- the whole `status:` block (`phase: Running`, `podIP`, `conditions`)

```bash
kubectl get pod hello-pod -o jsonpath='{.status.phase}{"  "}{.status.podIP}{"\n"}'
kubectl delete -f manifests/01-pod.yaml
```

### Lab 3: Deployment + Service, and Watch Reconciliation (15 min)

```bash
kubectl apply -f manifests/02-nginx-deployment.yaml -f manifests/03-nginx-service.yaml
kubectl get deployment,pods,svc -l app=nginx
kubectl get endpointslices -l kubernetes.io/service-name=nginx-service
```

**Spec vs status, side by side:**

```bash
kubectl get deployment nginx-deployment \
  -o jsonpath='desired={.spec.replicas}  ready={.status.readyReplicas}{"\n"}'
```

**Break reality and watch Kubernetes fix it.** Terminal 1:

```bash
kubectl get pods -l app=nginx -w
```

Terminal 2:

```bash
kubectl delete pod $(kubectl get pods -l app=nginx -o jsonpath='{.items[0].metadata.name}')
```

✅ A new Pod appears within seconds. Status went back to match spec.

Open the app:

```bash
kubectl port-forward service/nginx-service 8080:80
```

Visit **http://localhost:8080**, then press `Ctrl+C`.

### Lab 4: Change the File, Not the Cluster (10 min)

1. Edit `manifests/02-nginx-deployment.yaml`: change `replicas: 2` to `replicas: 4` and `image: nginx:1.27` to `image: nginx:1.27-alpine`.
2. Preview, then apply:

```bash
kubectl diff -f manifests/02-nginx-deployment.yaml
kubectl apply -f manifests/02-nginx-deployment.yaml
kubectl rollout status deployment/nginx-deployment
kubectl get pods -l app=nginx
```

✅ `diff` showed exactly what would change. 4 Pods are now running the new image.

> Change both values back afterwards and apply again. The file is always the source of truth.

### Lab 5: Let kubectl Write the YAML (10 min)

```bash
kubectl create deployment api --image=nginx:1.27 --replicas=3 --dry-run=client -o yaml
kubectl create service clusterip api --tcp=80:80 --dry-run=client -o yaml
kubectl run tester --image=busybox:1.36 --dry-run=client -o yaml -- sleep 3600
```

Nothing is created; kubectl only prints YAML. Save one and clean it up:

```bash
kubectl create deployment api --image=nginx:1.27 --replicas=3 --dry-run=client -o yaml > /tmp/api.yaml
cat /tmp/api.yaml
```

✍️ Remove the noise (`creationTimestamp: null`, `resources: {}`, `strategy: {}`, `status: {}`), add `resources` requests, and apply it. Then try the all-in-one file:

```bash
kubectl apply -f manifests/04-all-in-one.yaml
kubectl get all -n yaml-demo
kubectl exec -n yaml-demo deploy/shop -- printenv SHOP_NAME SHOP_CITY
```

### Lab 6: Debug 5 Broken Manifests 🐛 (20 min)

Each file in `broken/` has **one** problem. For each one:
1. Apply it: `kubectl apply -f broken/0X-....yaml`
2. Read the error **carefully**
3. Find and fix the problem, then apply again

Run the validator first to see all the results at once:

```bash
bash scripts/validate.sh
```

| File | Symptom |
|---|---|
| `01-tab-indent.yaml` | Fails before reaching the cluster |
| `02-wrong-indent.yaml` | The API server rejects a field |
| `03-wrong-apiversion.yaml` | "no matches for kind" |
| `04-selector-mismatch.yaml` | The API server rejects the Deployment |
| `05-service-no-endpoints.yaml` | Applies fine 😈, but the app is unreachable |

<details>
<summary>🔍 Reveal the answers (try first!)</summary>

**#1 Tab:** line 11 is indented with a **tab**. YAML forbids tabs for indentation.
Error: `found character that cannot start any token`.
Fix: replace the tab with spaces so `image:` lines up under `name:` (6 spaces). In VS Code: *View → Render Whitespace*.

**#2 Wrong indent:** `image:` is indented 2 spaces, so it belongs to `spec`, not the container. The container has no image, and `spec.image` isn't a real field.
Error: something like `unknown field "spec.image"` or `spec.containers[0].image: Required value`.
Fix: indent `image:` to line up under `name:`.

**#3 Wrong apiVersion:** Deployments are in `apps/v1`, not `v1`.
Error: `no matches for kind "Deployment" in version "v1"`.
Fix: `apiVersion: apps/v1`.

**#4 Selector mismatch:** `selector.matchLabels` says `app: payments`, the template says `app: payment`.
Error: `selector does not match template labels`.
Fix: make both exactly the same.

**#5 No endpoints:** the Service selector says `app: catalgo` (typo). The Pods are labelled `app: catalog`. No error, because a Service may legitimately select nothing.
Diagnose: `kubectl get endpointslices -l kubernetes.io/service-name=catalog` shows no endpoints.
Fix: `app: catalog` in the Service selector.

</details>

> 💡 Lesson from #5: "applied successfully" does **not** mean "works". Always verify: `get`, `describe`, endpoints, and an actual request.

### Lab 7: Clean Up (2 min)

```bash
kubectl delete -f manifests/ --ignore-not-found
kubectl delete deployment catalog broken-selector broken-api --ignore-not-found
kubectl delete service catalog --ignore-not-found
kubectl delete pod broken-tab broken-indent --ignore-not-found
kubectl get all
```

---

## 🏆 Challenges

1. **Write from scratch:** without copying, write a manifest for a Deployment `notes` (2 replicas, image `nginx:1.27`, label `app: notes`) **and** a Service for it, in one file. Validate with `--dry-run=server`, then apply.
2. **Labels vs annotations:** add an annotation and a new label to `hello-pod`. Which one can you use with `kubectl get pods -l ...`?
3. **Explain detective:** using only `kubectl explain`, find the field that sets how many old ReplicaSets a Deployment keeps for rollbacks.

---

## 11. Quiz and Interview Questions

### Self-check quiz

1. What are the 4 top-level parts of a Kubernetes object, and which one do you never write?
2. What is the `apiVersion` for a Deployment? For a Service?
3. Why must you never use a tab in YAML?
4. What's the difference between labels and annotations?
5. A Deployment's selector doesn't match its template labels. What happens?
6. A Service's selector has a typo. What happens?
7. Which command shows what `apply` would change, without changing anything?

<details>
<summary>Answers</summary>

1. `apiVersion`/`kind`, `metadata`, `spec`, `status`. You never write `status`.
2. `apps/v1` for a Deployment; `v1` for a Service.
3. YAML forbids tabs for indentation; the file fails to parse.
4. Labels are for selecting and grouping objects; annotations are notes for humans and tools, never used for selection.
5. The API server rejects it with an error.
6. No error. The Service gets no endpoints, so traffic goes nowhere.
7. `kubectl diff -f <file>` (and `--dry-run=server` validates without saving).

</details>

### 🎤 Interview questions

- What's the difference between `spec` and `status`? Who updates each?
- Explain declarative vs imperative management. Which would you use in production, and why?
- How do a Deployment, its Pods and a Service find each other?
- How do you find the right `apiVersion` for a resource you've never used?
- A teammate says "I applied it and got no errors, so it works". What would you check?

---

➡️ **Next:** Deployments & ReplicaSets: scaling, rolling updates and rollbacks.
