# YAML Configuration File in Kubernetes

In Kubernetes you don't click buttons to create things. You **write down what you want** in a YAML file and hand it to Kubernetes. Kubernetes then works to make reality match your file.

This lesson uses two files from this folder:

- `nginx-deployment.yaml` – runs 2 nginx Pods
- `nginx-service.yaml` – gives those Pods one stable address

---

## The header: `apiVersion` and `kind`

Every file starts with two lines:

| Field | Deployment | Service | Meaning |
|---|---|---|---|
| `apiVersion` | `apps/v1` | `v1` | Which API group/version defines this object |
| `kind` | `Deployment` | `Service` | What type of object you are creating |

Each kind lives in its own API group, so the `apiVersion` differs. Look it up any time with:

```bash
kubectl api-resources | grep -i deployment
```

---

## Each configuration file has 3 parts

### 1) metadata – "Who is this?"

```yaml
metadata:
  name: nginx-deployment
  labels:
    app: nginx
```

- `name` must be unique for that kind inside a namespace.
- `labels` are key/value tags. They look small, but they are how objects find each other (see below).

### 2) specification (`spec`) – "What do I want?"

This is the **desired state**. Its contents depend on the `kind`:

- Deployment `spec`: `replicas`, `selector`, `template`
- Service `spec`: `selector`, `ports`

Every kind has its own fields. Check them with:

```bash
kubectl explain deployment.spec
kubectl explain service.spec.ports
```

### 3) status – "What is actually happening?"

You **never write** `status`. Kubernetes generates and adds it automatically.

| | Where it comes from | Example |
|---|---|---|
| **Desired** | Your `spec` | `replicas: 2` |
| **Actual** | Kubernetes' `status` | `readyReplicas: 1` |

If desired ≠ actual, Kubernetes fixes it. If one Pod crashes, `status` shows 1 ready Pod, the Deployment controller notices the gap, and starts a new Pod until 2 are ready again. This is the **reconciliation loop**, and it's the basis of self-healing.

**Where does `status` come from?** From **etcd**, the cluster's database (from the Architecture lesson). Controllers keep writing the latest actual state there.

See it yourself after applying the file:

```bash
kubectl get deployment nginx-deployment -o yaml
```

Scroll to the bottom and you'll find a `status:` block you never wrote, plus extra metadata such as `uid`, `creationTimestamp` and `resourceVersion`.

---

## The `template`: a config inside a config

In the Deployment, `spec.template` is the **blueprint for each Pod**. It has its own `metadata` and `spec`:

```yaml
template:
  metadata:
    labels:
      app: nginx
  spec:
    containers:
      - name: nginx
        image: nginx:1.27
        ports:
          - containerPort: 80
```

- Outer `spec` → configures the **Deployment**
- Inner `template.spec` → configures the **Pod** (which image, which port)

---

## Labels & selectors: how the files connect

```
Deployment.spec.selector.matchLabels   app: nginx  ─┐
Deployment.spec.template.metadata.labels app: nginx ─┼─ must match
Service.spec.selector                  app: nginx  ─┘
```

1. The Pods are created with the label `app: nginx`.
2. The Deployment uses `matchLabels: app: nginx` to know which Pods it owns.
3. The Service uses `selector: app: nginx` to know which Pods should receive its traffic.

Change one of these labels and the link breaks.

### Ports

```
client ──► Service port: 80 ──► targetPort: 80 ──► containerPort: 80 (nginx)
```

`targetPort` in the Service must match `containerPort` in the Pod.

---

## Hands-on

```bash
# Create / update
kubectl apply -f nginx-deployment.yaml
kubectl apply -f nginx-service.yaml

# Check
kubectl get deployment,pods,service
kubectl get pods --show-labels
kubectl describe service nginx-service   # Endpoints = Pod IPs selected by label

# Self-healing in action: delete a Pod and watch a new one appear
kubectl delete pod <one-nginx-pod-name>
kubectl get pods -w

# See the auto-generated status
kubectl get deployment nginx-deployment -o yaml

# Clean up
kubectl delete -f nginx-service.yaml -f nginx-deployment.yaml
```

Try changing `replicas: 2` to `3`, run `kubectl apply` again, and see how the actual state follows the desired state.

---

## YAML rules that trip beginners

- Indentation is **spaces only**, never tabs. Use 2 spaces per level.
- `key: value` requires a space after the colon.
- A `-` starts a **list item** (`containers`, `ports`).
- Indentation decides nesting. One wrong space means a different structure or an error.
- Validate before applying: `kubectl apply -f file.yaml --dry-run=client`

---

## Best practice

Keep these YAML files in **Git**, next to your application code. Then your infrastructure is versioned, reviewable and repeatable. This is Infrastructure as Code, and it leads to GitOps.

---

## Quick check

1. Which part of the file do you never write yourself? → `status`
2. Where does Kubernetes get the actual state from? → etcd
3. How does a Service know which Pods to send traffic to? → labels + `selector`
4. What happens if desired `replicas: 2` but only 1 Pod is running? → The controller creates another Pod (reconciliation).
