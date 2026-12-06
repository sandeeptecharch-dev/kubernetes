# Day 20: StatefulSets 🗃️

> A Deployment treats Pods like **cattle**: identical, replaceable, random names. A database cluster needs **pets**: `db-0` is the primary, `db-1` and `db-2` copy from it, each with **its own disk** and a name that **never changes**. That's a **StatefulSet**. Today you'll see stable names, stable DNS, one disk per replica, ordered start-up and updates, and why most teams still reach for a database **operator** in production.

⏱️ **Time:** about 2 hours · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** intermediate

🏠 [Course home](../README.md) · ⬅️ [Day 19: Scheduling](../module-19-scheduling/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: databases don't fit in a Deployment](#1-the-problem-databases-dont-fit-in-a-deployment)
2. [What a StatefulSet guarantees](#2-what-a-statefulset-guarantees)
3. [Anatomy of a StatefulSet](#3-anatomy-of-a-statefulset)
4. [Stable names and DNS: the headless Service](#4-stable-names-and-dns-the-headless-service)
5. [Stable storage: volumeClaimTemplates](#5-stable-storage-volumeclaimtemplates)
6. [Order: start-up, scaling and updates](#6-order-start-up-scaling-and-updates)
7. [What a StatefulSet does NOT do](#7-what-a-statefulset-does-not-do)
8. [Deployment vs StatefulSet](#8-deployment-vs-statefulset)
9. [Hands-on labs](#9-hands-on-labs)
10. [Break and fix](#10-break-and-fix)
11. [StatefulSet debugging checklist](#11-statefulset-debugging-checklist)
12. [Commands cheat sheet](#12-commands-cheat-sheet)
13. [Quiz and interview questions](#13-quiz-and-interview-questions)

---

## Files in This Folder

```
module-20-statefulsets/
├── README.md                              ← you are here
├── manifests/
│   ├── 00-namespace.yaml                  ← namespace "day20"
│   ├── 01-deployment-for-comparison.yaml  ← the same app as a Deployment
│   ├── 02-statefulset.yaml                ← headless Service + StatefulSet "web" (3 replicas, 1 disk each)
│   ├── 03-client.yaml                     ← busybox client for DNS and HTTP tests
│   ├── 04-parallel.yaml                   ← podManagementPolicy: Parallel
│   └── 05-postgres-statefulset.yaml       ← Postgres the StatefulSet way
├── broken/                                ← 4 StatefulSet mysteries (section 10)
│   ├── 01-no-headless-service.yaml
│   ├── 02-service-not-headless.yaml
│   ├── 03-grow-volume-template.yaml
│   └── 04-stuck-at-zero.yaml
└── scripts/
    ├── sts-watch.sh                       ← live view: Pods in order, IPs, nodes, PVCs
    └── dns-test.sh                        ← call every Pod by its own DNS name
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-20-statefulsets`

---

## 1. The Problem: Databases Don't Fit in a Deployment

On Day 16 you ran Postgres in a Deployment with 1 replica, and on Day 16 Broken #4 you saw what happens with more: replicas can't share one RWO disk. Now imagine a real 3-node database cluster:

| A database cluster needs | A Deployment gives you |
|---|---|
| **Known names**: "`db-0` is the primary, replicas connect to `db-0`" | Random names: `db-7c9f4d8b2-x2k9p`, new on every restart |
| A **stable address per member** | One Service address that load-balances to anyone |
| **Its own disk per member**, following it across restarts | One PVC shared by all, or none |
| **Ordered** start-up: primary first, then replicas | All Pods at once |
| Careful, **one-at-a-time** updates | A rolling update that may run old and new side by side |

### 🐄 Cattle vs 🐶 pets

| | Cattle (Deployment) | Pets (StatefulSet) |
|---|---|---|
| Names | Numbers on a tag; you don't care which | Names: Tommy, Bruno, Sheru |
| One gets sick | Replace it with any other | Treat **that one**; it comes back as the same pet |
| Its belongings | Shared | Its **own** bed and bowl (its disk) |
| Examples | Web servers, APIs, workers | Databases, Kafka, ZooKeeper, Elasticsearch, etcd |

---

## 2. What a StatefulSet Guarantees

| Guarantee | What you get | Example |
|---|---|---|
| **Stable name** | Pods named `<sts>-0`, `<sts>-1`, … forever | `web-0`, `web-1`, `web-2` |
| **Stable DNS name** | Each Pod gets its own DNS record (via a headless Service) | `web-0.web.day20.svc.cluster.local` |
| **Stable storage** | Each Pod gets **its own** PVC, and gets the **same one back** after restarts or rescheduling | `data-web-0` always belongs to `web-0` |
| **Ordered start-up** | `web-0` must be Running and Ready before `web-1` is created | |
| **Ordered scale-down** | Highest number removed first: `web-2`, then `web-1` | |
| **Ordered updates** | Updated one at a time, **highest first**: `web-2` → `web-1` → `web-0` | |

> 💡 The **IP address is NOT stable**. A recreated `web-1` gets a new IP but the same name, DNS name and disk. That's why clients use the **DNS name**.

---

## 3. Anatomy of a StatefulSet

From [`manifests/02-statefulset.yaml`](manifests/02-statefulset.yaml):

```yaml
apiVersion: v1
kind: Service
metadata:
  name: web
spec:
  clusterIP: None                   # ① HEADLESS Service: gives each Pod a DNS name
  selector: { app: web }
  ports: [{ name: http, port: 80 }]
---
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: web
spec:
  serviceName: web                  # ② must name the headless Service
  replicas: 3
  selector:
    matchLabels: { app: web }
  template:                         # ③ the Pod template, like a Deployment
    metadata:
      labels: { app: web }
    spec:
      containers:
        - name: nginx
          image: nginx:1.27-alpine
          volumeMounts:
            - name: data
              mountPath: /usr/share/nginx/html
  volumeClaimTemplates:             # ④ a PVC template: one PVC per Pod
    - metadata:
        name: data
      spec:
        accessModes: [ReadWriteOnce]
        resources:
          requests:
            storage: 100Mi
```

| Field | Notes |
|---|---|
| `serviceName` | The headless Service that gives Pods DNS names. **You** must create it ([Broken #1](#10-break-and-fix)) |
| `volumeClaimTemplates` | Creates PVCs named `<template-name>-<pod-name>`: `data-web-0`, `data-web-1`… |
| `podManagementPolicy` | `OrderedReady` (default, one by one) or `Parallel` |
| `updateStrategy` | `RollingUpdate` (default, with optional `partition`) or `OnDelete` |
| `persistentVolumeClaimRetentionPolicy` | What happens to PVCs when the StatefulSet is deleted or scaled down (default: **keep them**) |

---

## 4. Stable Names and DNS: the Headless Service

A normal Service has one ClusterIP. A **headless** Service (`clusterIP: None`, Day 10) has none; DNS returns the Pod IPs. For a StatefulSet's headless Service, CoreDNS (Day 14) also creates **one record per Pod**:

```
web.day20.svc.cluster.local         → 10.244.1.5, 10.244.2.7, 10.244.3.4   (all ready Pods)
web-0.web.day20.svc.cluster.local   → 10.244.1.5                           (just web-0)
web-1.web.day20.svc.cluster.local   → 10.244.2.7
web-2.web.day20.svc.cluster.local   → 10.244.3.4
```

The pattern: **`<pod-name>.<service-name>.<namespace>.svc.cluster.local`**.

That's how a database replica finds its primary:

```
replica config:  primary_host = db-0.db.shop.svc.cluster.local
```

Even after `db-0` is rescheduled to another node with a new IP, that name still works.

> 💡 Apps that only need "any member" can still use a **normal** ClusterIP Service in addition, for load-balanced reads.

---

## 5. Stable Storage: volumeClaimTemplates

```
StatefulSet web (replicas: 3)
├── web-0 ── PVC data-web-0 ── PV (disk A)
├── web-1 ── PVC data-web-1 ── PV (disk B)
└── web-2 ── PVC data-web-2 ── PV (disk C)
```

| Event | What happens to the disk |
|---|---|
| `web-1` crashes or is deleted | A new `web-1` is created and **re-attaches `data-web-1`** |
| `web-1` moves to another node | Same: the PVC follows the **name** (if the storage can reach that node) |
| Scale 3 → 2 | `web-2` is deleted, but **`data-web-2` is kept** |
| Scale back 2 → 3 | The new `web-2` gets **`data-web-2` back**, with its old data |
| Delete the StatefulSet | By default, **all PVCs are kept** |

That "keep by default" is deliberate: deleting data should be a separate, conscious action. You can change it with:

```yaml
persistentVolumeClaimRetentionPolicy:
  whenDeleted: Retain     # or Delete
  whenScaled: Retain      # or Delete
```

> ⚠️ `volumeClaimTemplates` **can't be edited** after creation ([Broken #3](#10-break-and-fix)). To grow disks, resize each PVC directly (if the StorageClass allows it, Day 17).

---

## 6. Order: Start-Up, Scaling and Updates

### OrderedReady (default)

```
Create:     web-0 ──Ready──▶ web-1 ──Ready──▶ web-2
Scale down: web-2 removed ──▶ web-1 removed           (highest first)
Update:     web-2 updated ──Ready──▶ web-1 ──Ready──▶ web-0
```

If `web-0` never becomes Ready, **`web-1` is never created** ([Broken #4](#10-break-and-fix)). That's on purpose: a replica shouldn't start before the primary works.

### Parallel

```yaml
podManagementPolicy: Parallel
```

All Pods are created and deleted at once. Names, DNS and disks are still stable. Use it when members don't depend on start-up order. It speeds up scaling a lot.

### Updates and `partition` (a built-in canary)

```yaml
updateStrategy:
  type: RollingUpdate
  rollingUpdate:
    partition: 2        # only Pods with ordinal >= 2 get the new version
```

Set `partition: 2` and change the image: only `web-2` is updated. Test it. Lower the partition to `0` to update the rest ([Lab 6](#lab-6-rolling-update-and-a-canary-with-partition)).

> 💡 `updateStrategy: OnDelete` = nothing updates automatically; each Pod picks up the new template only when you delete it. Some database teams like that control.

---

## 7. What a StatefulSet Does NOT Do

| Myth | Reality |
|---|---|
| "It replicates my data" | ❌ It gives each Pod an identity and a disk. **The app** (Postgres, MySQL, Kafka…) must replicate data between members |
| "It does failover" | ❌ If the primary dies, Kubernetes restarts **that Pod**. Promoting a replica is the app's (or an operator's) job |
| "It backs up my data" | ❌ Use backups / VolumeSnapshots |
| "Scale down deletes the data" | ❌ PVCs are kept by default |
| "Deleting the StatefulSet stops Pods in order" | ❌ Not guaranteed. Scale to 0 first for an orderly shutdown |

### Operators: StatefulSets plus a brain

An **operator** is a controller that knows how to run one specific app: it creates the StatefulSet **and** handles replication, failover, backups and upgrades. Examples: **CloudNativePG** (Postgres), **Percona** operators (MySQL, MongoDB), **Strimzi** (Kafka), **ECK** (Elasticsearch). In production, teams usually choose an operator, or a managed database (RDS, Cloud SQL, Azure Database), over a hand-written StatefulSet.

> 🎓 So why learn StatefulSets? Every operator is built on them. When something breaks, you'll be reading StatefulSet events.

---

## 8. Deployment vs StatefulSet

| | Deployment | StatefulSet |
|---|---|---|
| Pod names | Random (`web-7c9f-x2k9p`) | Ordered (`web-0`, `web-1`) |
| Per-Pod DNS name | ❌ | ✅ via headless Service |
| Storage | Shared PVC or none | **One PVC per Pod**, follows the name |
| Start-up / scale order | All at once | One by one (or Parallel) |
| Updates | New ReplicaSet, surge, fast | One Pod at a time, highest first; `partition` |
| Replaced Pod | A brand-new identity | **The same** identity and disk |
| Use for | Stateless apps | Databases, queues, clustered apps |

---

## 9. Hands-on Labs

### Before you start

```bash
kubectl apply -f manifests/00-namespace.yaml
kubectl config set-context --current --namespace=day20   # so you can skip -n day20
kubectl apply -f manifests/03-client.yaml
```

> 💡 Keep `bash scripts/sts-watch.sh` running in a second terminal from Lab 2 on.

---

### Lab 1: The Deployment way (for comparison)

```bash
kubectl apply -f manifests/01-deployment-for-comparison.yaml
kubectl get pods -l app=web-deploy
kubectl delete pod $(kubectl get pods -l app=web-deploy -o jsonpath='{.items[0].metadata.name}')
kubectl get pods -l app=web-deploy
```

✅ **Expected:** random names. The replacement Pod gets a **new random name**. Nobody can say "talk to member number 1".

```bash
kubectl delete deployment web-deploy
```

---

### Lab 2: Ordered start-up

In a second terminal: `bash scripts/sts-watch.sh`. Then:

```bash
kubectl apply -f manifests/02-statefulset.yaml
kubectl get pods -l app=web -w            # Ctrl+C when all 3 are Running
```

✅ **Expected:** `web-0` is created first. Only when it's **Ready** does `web-1` appear, then `web-2`. Never all at once.

```bash
kubectl get pvc
```

✅ **Expected:** `data-web-0`, `data-web-1`, `data-web-2`, all `Bound`. One disk **per Pod**, created from the template.

---

### Lab 3: Stable DNS names

```bash
bash scripts/dns-test.sh
```

✅ **Expected:** each Pod answers on its **own** name:

```
▶ web-0.web.day20.svc.cluster.local
    IP: 10.244.1.5
    I am web-0. My disk was created at 10:01:05.
      ...started again at 10:01:05 with IP 10.244.1.5
```

…and the headless Service `web` returns **all 3** IPs.

---

### Lab 4: Same name, same disk, new IP

Delete `web-1` and watch it come back:

```bash
kubectl delete pod web-1
kubectl wait --for=condition=Ready pod/web-1 --timeout=90s
kubectl exec client -- wget -qO- http://web-1.web
```

✅ **Expected:**

```
I am web-1. My disk was created at 10:01:12.          ← the ORIGINAL first-start note
  ...started again at 10:01:12 with IP 10.244.2.7
  ...started again at 10:09:40 with IP 10.244.2.9     ← new start, maybe a new IP
```

Same **name**, same **disk** (the old note is still there), maybe a different **IP**. The DNS name `web-1.web` still works because it always points at the current `web-1`.

---

### Lab 5: Scaling: order and kept disks

```bash
kubectl scale statefulset web --replicas=5
kubectl get pods -l app=web -w            # web-3, then web-4. Ctrl+C
kubectl scale statefulset web --replicas=2
kubectl get pods -l app=web -w            # web-4, then web-3, then web-2 removed. Ctrl+C
kubectl get pvc
```

✅ **Expected:** scale-up in order (`web-3` then `web-4`); scale-down in **reverse** (`web-4`, `web-3`, `web-2`). But **all 5 PVCs are still there**.

Scale back up and check `web-2`'s memory:

```bash
kubectl scale statefulset web --replicas=3
kubectl wait --for=condition=Ready pod/web-2 --timeout=90s
kubectl exec client -- wget -qO- http://web-2.web
```

✅ **Expected:** `web-2`'s **original** first-start note. It got `data-web-2` back.

> 🧹 `data-web-3` and `data-web-4` are still there too, unused, and on a cloud they'd still cost money. Delete PVCs on purpose when you no longer need them.

---

### Lab 6: Rolling update and a canary with partition

Update the image and watch the order:

```bash
kubectl set image statefulset/web nginx=nginx:1.28-alpine
kubectl rollout status statefulset/web
kubectl get pods -l app=web -o custom-columns=POD:.metadata.name,IMAGE:.spec.containers[0].image
```

✅ **Expected:** in `sts-watch.sh`: `web-2` updated first, then `web-1`, then `web-0`, each waiting for the previous one to be Ready.

Now a **canary**: update only `web-2`:

```bash
kubectl patch statefulset web -p '{"spec":{"updateStrategy":{"rollingUpdate":{"partition":2}}}}'
kubectl set image statefulset/web nginx=nginx:1.27-alpine
sleep 20
kubectl get pods -l app=web -o custom-columns=POD:.metadata.name,IMAGE:.spec.containers[0].image
```

✅ **Expected:** only `web-2` runs `1.27`; `web-0` and `web-1` stay on `1.28`. Happy with it? Release to everyone:

```bash
kubectl patch statefulset web -p '{"spec":{"updateStrategy":{"rollingUpdate":{"partition":0}}}}'
kubectl rollout status statefulset/web
```

---

### Lab 7: Parallel start-up

```bash
kubectl apply -f manifests/04-parallel.yaml
kubectl get pods -l app=fast -w           # Ctrl+C when all 4 are Running
```

✅ **Expected:** `fast-0` to `fast-3` are created **at the same time**. Names and DNS (`fast-2.fast`) are still stable.

---

### Lab 8: Postgres the StatefulSet way

```bash
kubectl apply -f manifests/05-postgres-statefulset.yaml
kubectl wait --for=condition=Ready pod/postgres-0 --timeout=180s
kubectl get pvc pgdata-postgres-0
```

Add data, using the **stable DNS name** from another Pod:

```bash
kubectl exec postgres-0 -- psql -U shop -d shop -c \
  "CREATE TABLE courses (name text); INSERT INTO courses VALUES ('Kubernetes'),('Terraform');"
kubectl run psql-client --rm -it --restart=Never --image=postgres:17-alpine \
  --env=PGPASSWORD=lab-only-pg-pass -- \
  psql -h postgres-0.postgres.day20.svc.cluster.local -U shop -d shop -c "SELECT * FROM courses;"
```

Kill it and check:

```bash
kubectl delete pod postgres-0
kubectl wait --for=condition=Ready pod/postgres-0 --timeout=180s
kubectl exec postgres-0 -- psql -U shop -d shop -c "SELECT * FROM courses;"
```

✅ **Expected:** a new `postgres-0`, same name, same DNS name, same disk, **both rows still there**. Compared with Day 16, the name and DNS address are now stable too, and adding replicas would give each its own disk.

> ⚠️ Setting `replicas: 3` here would **not** give you a replicated database. You'd get 3 separate, empty databases. Replication is configured inside Postgres; that's what operators automate.

---

### Clean up

PVCs survive the StatefulSets on purpose, so delete them explicitly:

```bash
kubectl delete statefulset web fast postgres --ignore-not-found
kubectl get pvc                           # still there!
kubectl config set-context --current --namespace=default
kubectl delete namespace day20            # deletes the PVCs (and, with Delete reclaim, their disks)
```

---

## 10. Break and Fix

```bash
kubectl apply -f manifests/00-namespace.yaml -f manifests/03-client.yaml
```

| # | File | Setup | Symptom |
|---|---|---|---|
| 1 | `01-no-headless-service.yaml` | none | Pods Running, but `cache-0.cache...` doesn't resolve |
| 2 | `02-service-not-headless.yaml` | none | The Service name resolves, `queue-0.queue...` doesn't |
| 3 | `03-grow-volume-template.yaml` | `manifests/02-statefulset.yaml` applied | `apply` fails: `Forbidden: updates to statefulset spec...` |
| 4 | `04-stuck-at-zero.yaml` | none | Only `kafka-0` exists, `READY 0/1`; `kafka-1` and `kafka-2` never appear |

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 No headless Service.** `serviceName: cache` names a Service that doesn't exist. Kubernetes doesn't check that; the Pods start fine, but there's no DNS zone for their names. Create a headless Service named `cache` with `clusterIP: None` and `selector: {app: cache}`. The names resolve within seconds; no Pod restart needed.

**#2 Service isn't headless.** `queue` is a normal ClusterIP Service. DNS gives the Service one virtual IP, but per-Pod records (`queue-0.queue`) only exist for **headless** Services. `clusterIP` can't be changed in place: delete the Service and recreate it with `clusterIP: None`.

**#3 Editing volumeClaimTemplates.** Most of a StatefulSet's spec is immutable; you may change things like `replicas`, `template`, `updateStrategy`, `persistentVolumeClaimRetentionPolicy` and `minReadySeconds`, but **not** `volumeClaimTemplates`. To grow the disks:

1. resize each existing PVC: `kubectl patch pvc data-web-0 -p '{"spec":{"resources":{"requests":{"storage":"500Mi"}}}}'` (needs a StorageClass that allows and supports expansion, Day 17)
2. so **new** replicas also get the new size: delete the StatefulSet **without deleting its Pods** (`kubectl delete sts web --cascade=orphan`), then apply it with the new template. The recreated StatefulSet adopts the running Pods.

**#4 OrderedReady waits for kafka-0.** The readiness probe checks port 9092, but nginx listens on 80, so `kafka-0` is never Ready, and with `OrderedReady` the StatefulSet **won't create `kafka-1`** until it is. Fix the probe (`port: 80`) and apply. Note: if a **rolling update** gets stuck on a broken Pod, fixing the template may not be enough; you may need to delete the stuck Pod so it's recreated from the fixed template.

</details>

Clean up: `kubectl delete namespace day20`

---

## 11. StatefulSet Debugging Checklist

| Symptom | Check |
|---|---|
| Only `<name>-0` exists | Is `-0` Ready? (`OrderedReady` waits.) `kubectl describe pod <name>-0` |
| Pod `Pending` | Its PVC: `kubectl describe pvc <tmpl>-<pod>` (StorageClass, zone, Day 16–17) |
| Per-Pod DNS name fails | Headless Service exists? Same name as `serviceName`? `clusterIP: None`? Selector matches? |
| Update stuck | `kubectl rollout status sts/<name>`; a broken Pod may need deleting after you fix the template |
| Can't change the spec | Only some fields are mutable (see Broken #3) |
| Old data appears in a "new" replica | Expected: it reused a kept PVC. Delete the PVC to start fresh |
| Storage costs keep growing | Leftover PVCs from scale-downs: `kubectl get pvc` |

---

## 12. Commands Cheat Sheet

| Task | Command |
|---|---|
| List | `kubectl get statefulset` (short: `sts`) |
| Details + events | `kubectl describe sts <name>` |
| Pods in order | `kubectl get pods -l app=<name> --sort-by=.metadata.name` |
| Their PVCs | `kubectl get pvc` (named `<template>-<sts>-<n>`) |
| Scale | `kubectl scale sts <name> --replicas=5` |
| Update image | `kubectl set image sts/<name> <container>=<image>` |
| Watch an update | `kubectl rollout status sts/<name>` |
| Canary with partition | `kubectl patch sts <name> -p '{"spec":{"updateStrategy":{"rollingUpdate":{"partition":2}}}}'` |
| History / undo | `kubectl rollout history sts/<name>` · `kubectl rollout undo sts/<name>` |
| Orderly shutdown | `kubectl scale sts <name> --replicas=0` then delete |
| Delete but keep Pods | `kubectl delete sts <name> --cascade=orphan` |
| Per-Pod DNS name | `<pod>.<service>.<namespace>.svc.cluster.local` |

---

## 13. Quiz and Interview Questions

### Self-check quiz

1. What three things does a StatefulSet keep stable for each Pod?
2. What is `serviceName` for, and what kind of Service must it be?
3. What's the DNS name of Pod `db-2` in StatefulSet `db`, namespace `shop`?
4. `web-1` is deleted. What comes back: name? disk? IP?
5. You scale from 5 to 3. Which Pods are removed, and what happens to their PVCs?
6. In what order does a rolling update replace Pods?
7. What does `partition: 2` do?
8. Does a StatefulSet with `replicas: 3` give you a replicated database?

<details>
<summary>Answers</summary>

1. Its name (ordinal), its DNS name, and its storage (its own PVC).
2. It names the **headless** Service (`clusterIP: None`) that gives each Pod its own DNS record.
3. `db-2.db.shop.svc.cluster.local`
4. Same name and same disk (PVC); the IP may be different.
5. `web-4` then `web-3`. Their PVCs are kept (by default), and reattached if you scale back up.
6. One at a time, from the highest ordinal down to 0, each waiting for the previous one to be Ready.
7. Only Pods with ordinal ≥ 2 get the new template; the others keep the old one. A built-in canary.
8. No. You get 3 instances, each with its own disk. Replication must be set up inside the database, usually by an operator.

</details>

### 🎤 Interview questions

- When would you use a StatefulSet instead of a Deployment?
- What is a headless Service, and why does a StatefulSet need one?
- How does a StatefulSet make sure a Pod gets the same disk back after rescheduling?
- What happens to PVCs when you scale down or delete a StatefulSet? How can you change that?
- How would you resize the disks of a running StatefulSet?
- A StatefulSet rollout is stuck. How do you troubleshoot it?
- Would you run a production database with a plain StatefulSet, an operator, or a managed cloud database? Why?

---

➡️ **Next:** Day 21: DaemonSets, Jobs and CronJobs: one Pod per node, and work that runs to completion.
