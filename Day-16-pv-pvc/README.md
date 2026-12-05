# Day 16: Persistent Volumes and Claims (PV & PVC) 💾

> Delete a Pod and everything it wrote is **gone**. Fine for a web server, a disaster for a database. Today you learn how Kubernetes keeps data alive after Pods die: **PersistentVolumes** (the disks), **PersistentVolumeClaims** (the requests for disks) and **StorageClasses** (the machines that create disks on demand). You'll run a real Postgres database, delete its Pod, and watch your data come back.

⏱️ **Time:** about 2 hours · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** intermediate

🏠 [Course home](../README.md) · ⬅️ [Day 15: Ingress](../module-15-ingress/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: containers forget everything](#1-the-problem-containers-forget-everything)
2. [Volumes you already know](#2-volumes-you-already-know)
3. [PV, PVC and StorageClass](#3-pv-pvc-and-storageclass)
4. [Dynamic vs static provisioning](#4-dynamic-vs-static-provisioning)
5. [Access modes](#5-access-modes)
6. [The lifecycle: Available, Bound, Released](#6-the-lifecycle-available-bound-released)
7. [Reclaim policy: what happens when you delete the claim?](#7-reclaim-policy-what-happens-when-you-delete-the-claim)
8. [StorageClass in detail](#8-storageclass-in-detail)
9. [Storage in the cloud: CSI drivers](#9-storage-in-the-cloud-csi-drivers)
10. [Hands-on labs](#10-hands-on-labs)
11. [Break and fix](#11-break-and-fix)
12. [Storage debugging checklist](#12-storage-debugging-checklist)
13. [Commands cheat sheet](#13-commands-cheat-sheet)
14. [Quiz and interview questions](#14-quiz-and-interview-questions)

---

## Files in This Folder

```
module-16-pv-pvc/
├── README.md                          ← you are here
├── manifests/
│   ├── 00-namespace.yaml              ← namespace "day16"
│   ├── 01-emptydir-pod.yaml           ← scratch space that dies with the Pod
│   ├── 02-pvc-dynamic.yaml            ← "I need 1Gi" → a disk is created for you
│   ├── 03-writer-pod.yaml             ← writes to the PVC every 5 seconds
│   ├── 04-static-pv.yaml              ← a PV made by hand (static provisioning)
│   ├── 05-static-pvc.yaml             ← a claim that binds to that PV + a Pod
│   ├── 06-postgres.yaml               ← Postgres with a PVC: data survives Pod deletion
│   └── 07-storageclass-retain.yaml    ← your own StorageClass that keeps data on delete
├── broken/                            ← 4 storage mysteries (section 11)
│   ├── 01-unknown-storageclass.yaml
│   ├── 02-rwx-not-supported.yaml
│   ├── 03-too-big-for-pv.yaml
│   └── 04-rwo-across-nodes.yaml
└── scripts/
    ├── storage-watch.sh               ← live view: StorageClasses, PVs, PVCs, Pods
    └── where-is-my-data.sh            ← follow a PVC down to the folder on the node
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-16-pv-pvc`

> 🖥️ Use a multi-node kind cluster (1 control plane + 2 workers) from [Day 4](../module-04-kind-kubectl/README.md). Broken #4 needs 2 workers.

---

## 1. The Problem: Containers Forget Everything

A container's filesystem is **temporary**. It's built from the image every time the container starts.

```
Day 1, 10:00   Postgres Pod starts. Users sign up. 500 rows in the users table. 🎉
Day 1, 14:00   The node is restarted for a security patch. The Pod is recreated.
Day 1, 14:01   users table: 0 rows. 😱
```

| What happens | Container filesystem |
|---|---|
| Container crashes and restarts | ❌ Lost |
| Pod deleted or rescheduled | ❌ Lost |
| Rolling update (Day 9) | ❌ Lost: new Pods, new filesystems |

Stateless apps (web servers, APIs) don't care. **Stateful** apps do: databases, message queues, file uploads, search indexes. They need storage that lives **outside** the Pod's lifetime.

---

## 2. Volumes You Already Know

A **volume** is a folder mounted into a container. Kubernetes has many types; their big difference is **how long the data lives**:

| Volume | Data lives as long as | Seen on |
|---|---|---|
| Container filesystem | the **container** | every container |
| `emptyDir` | the **Pod** (survives container restarts, not Pod deletion) | Lab 1 |
| `configMap` / `secret` | the ConfigMap / Secret object | Day 12 |
| `hostPath` | the **node's** folder (but your Pod might move to another node!) | Lab 5 |
| **`persistentVolumeClaim`** | **until you delete the claim** (or longer, with Retain) | today ✅ |

`emptyDir` is great for scratch space shared by containers in one Pod (a cache, files passed to a sidecar). For real data, you need a **PersistentVolume**.

---

## 3. PV, PVC and StorageClass

Three objects, three roles:

| Object | What it is | Namespaced? | Who creates it |
|---|---|---|---|
| **PersistentVolume (PV)** | An actual piece of storage: a cloud disk, an NFS share, a folder on a node | ❌ No, cluster-wide | An admin by hand, **or** a provisioner automatically |
| **PersistentVolumeClaim (PVC)** | A **request**: "I need 1Gi, read-write, of class `standard`" | ✅ Yes | The app team |
| **StorageClass** | A **recipe** for making PVs on demand: which provisioner, which disk type, what to do on delete | ❌ No | The platform team (or the cloud, by default) |

The Pod never talks to the disk directly. It only names the **claim**:

```
Pod ──uses──▶ PVC "postgres-data" ──bound to──▶ PV "pvc-7f3a..." ──is──▶ the real disk
                (1Gi, RWO)                         (made by StorageClass "standard")
```

### 🏠 Think of renting a flat

| Renting | Kubernetes |
|---|---|
| A flat that exists (address, size) | **PV** |
| Your rental application: "2BHK, under ₹20k, near metro" | **PVC** |
| The broker matching applications to flats | The **PV controller** (binding) |
| A builder who builds a new flat to order | **StorageClass** + provisioner (dynamic provisioning) |
| Moving into the flat | A **Pod** mounting the PVC |
| You move out: does the landlord clear the flat or keep your stuff? | **Reclaim policy**: `Delete` or `Retain` |

Why split it this way? **Separation of concerns.** App developers ask for "1Gi of fast disk" without knowing whether it's AWS EBS, Azure Disk or NFS. The same app YAML works on every cloud.

---

## 4. Dynamic vs Static Provisioning

### Dynamic (what you'll use 95% of the time)

```
1. You create a PVC: 1Gi, storageClassName: standard
2. The StorageClass's provisioner creates a disk and a matching PV
3. The PVC is Bound to that PV
4. Your Pod mounts the PVC
```

No admin needed. On kind, the `standard` class uses the **local-path** provisioner, which creates a folder on a node. On a cloud, it creates a real cloud disk.

### Static (pre-created disks)

```
1. An admin creates PVs by hand (an existing NFS share, a disk with old data)
2. You create a PVC that matches one: same storageClassName, enough size, compatible access mode
3. Kubernetes binds them
```

How a PVC is matched to an existing PV:

| PVC asks for | PV must have |
|---|---|
| `storageClassName: X` | the same class name (`""` matches only PVs with no class) |
| `accessModes` | at least those modes |
| `storage: 300Mi` | **at least** 300Mi. The PVC gets the **whole** PV, even if it's bigger |
| (optional) `selector` or `volumeName` | those labels or that exact PV |

> 💡 A PV and a PVC bind **one-to-one**. A 500Mi PV bound to a 300Mi claim can't be split; the other 200Mi is unused.

---

## 5. Access Modes

| Mode | Short | Meaning |
|---|---|---|
| **ReadWriteOnce** | RWO | Read-write by **one node** at a time (several Pods **on that node** can share it) |
| **ReadOnlyMany** | ROX | Read-only by many nodes |
| **ReadWriteMany** | RWX | Read-write by many nodes at once |
| **ReadWriteOncePod** | RWOP | Read-write by exactly **one Pod** in the whole cluster |

What your storage actually supports matters more than what you ask for:

| Storage | RWO | RWX |
|---|---|---|
| Cloud block disks (AWS EBS, Azure Disk, GCE PD) | ✅ | ❌ |
| kind local-path | ✅ | ❌ ([Broken #2](#11-break-and-fix)) |
| Network file systems (NFS, AWS EFS, Azure Files, GCP Filestore) | ✅ | ✅ |

> ⚠️ **"Once" means one NODE, not one Pod.** And **a block disk can't be shared by Pods on different nodes**. That's why scaling a Deployment with an RWO volume across nodes fails ([Broken #4](#11-break-and-fix)), and why databases use one disk per replica (StatefulSets, a later day).

---

## 6. The Lifecycle: Available, Bound, Released

```
           create PV                     PVC matches                    PVC deleted
(admin or provisioner) ──▶  Available  ─────────────▶  Bound  ─────────────────────▶  Released
                                                                                        │
                                       reclaimPolicy: Delete → PV and disk deleted ◀────┤
                                       reclaimPolicy: Retain → stays Released,   ◀──────┘
                                                               data kept, admin decides
```

| Status | Meaning |
|---|---|
| PVC **Pending** | No PV yet. Normal for a moment; a problem if it lasts (section 12) |
| PV **Available** | Free, waiting for a claim |
| **Bound** | PV and PVC are paired |
| PV **Released** | Its claim was deleted; with Retain, data is still there but it won't bind to a new claim by itself |
| PV **Failed** | Automatic cleanup failed |

### Protection against accidents

While a Pod is using a PVC, you **can't** really delete it: Kubernetes adds a `kubernetes.io/pvc-protection` finalizer and the PVC waits in `Terminating` until no Pod uses it. Same for a PV bound to a claim. You'll see this in [Lab 4](#lab-4-try-to-delete-a-pvc-in-use).

---

## 7. Reclaim Policy: What Happens When You Delete the Claim?

| `persistentVolumeReclaimPolicy` | After the PVC is deleted | Use for |
|---|---|---|
| **Delete** | The PV **and the real disk** are deleted. Data gone | Dev/test, easily rebuilt data. **Default for dynamic StorageClasses** |
| **Retain** | The PV stays (Released), the disk and data stay. An admin cleans up or reuses it | Production databases, anything you can't lose |
| ~~Recycle~~ | (Deprecated: used to wipe the files and reuse the PV) | Don't use |

> 😱 **Real-world horror story pattern:** someone runs `kubectl delete namespace staging`, which deletes the PVCs, which (with `Delete`) deletes the cloud disks. Hours of data, gone. Production data deserves `Retain` **and** backups.

> 💡 You can change the policy of an existing PV: `kubectl patch pv <name> -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'`

---

## 8. StorageClass in Detail

```bash
kubectl get storageclass
# NAME                 PROVISIONER             RECLAIMPOLICY   VOLUMEBINDINGMODE      ALLOWVOLUMEEXPANSION
# standard (default)   rancher.io/local-path   Delete          WaitForFirstConsumer   false
```

```yaml
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: standard-retain
provisioner: rancher.io/local-path       # WHO creates the disks
reclaimPolicy: Retain                    # what happens on PVC delete
volumeBindingMode: WaitForFirstConsumer  # WHEN to create the disk
allowVolumeExpansion: false              # can PVCs grow later?
parameters: {}                           # provisioner-specific: disk type, IOPS, encryption...
```

| Field | Notes |
|---|---|
| `(default)` | One class can be the default (annotation `storageclass.kubernetes.io/is-default-class: "true"`). PVCs **without** a `storageClassName` use it |
| `volumeBindingMode: Immediate` | Create the disk as soon as the PVC appears |
| `volumeBindingMode: WaitForFirstConsumer` | Wait until a **Pod** uses the PVC, then create the disk **where that Pod is scheduled** (right node, right zone). That's why kind PVCs stay `Pending` until a Pod uses them. **Not a bug!** |
| `allowVolumeExpansion: true` | Edit a PVC's `storage` to a bigger number and the disk grows (supported by most cloud drivers; not by local-path) |
| `parameters` | e.g. on AWS: `type: gp3`, `iops: "3000"`, `encrypted: "true"` |

> 💡 Platform teams often offer several classes, like `standard`, `fast-ssd` and `standard-retain`, so app teams choose by name, not by cloud details.

---

## 9. Storage in the Cloud: CSI Drivers

Storage plugins are separate from Kubernetes itself. They implement the **Container Storage Interface (CSI)** and run as Pods in the cluster:

| Platform | CSI driver | Typical block (RWO) | Typical shared (RWX) |
|---|---|---|---|
| AWS EKS | EBS CSI, EFS CSI | EBS `gp3` | EFS |
| Azure AKS | Azure Disk CSI, Azure Files CSI | Managed Disk | Azure Files |
| Google GKE | GCE PD CSI, Filestore CSI | Persistent Disk | Filestore |
| On-prem | Ceph (Rook), Longhorn, NFS, vendor drivers | Ceph RBD, Longhorn | CephFS, NFS |
| kind / dev | local-path | a node folder | ❌ |

> ⚠️ Cloud block disks live in **one availability zone**. A Pod using one can only run on nodes in that zone. `WaitForFirstConsumer` helps by creating the disk in the zone where the Pod lands.

> 💰 Deleting a cluster doesn't always delete its disks. Check the cloud console for leftover volumes after cloud labs.

---

## 10. Hands-on Labs

### Before you start

```bash
kubectl get nodes                      # ideally 1 control plane + 2 workers
kubectl get storageclass               # kind: "standard (default)"
kubectl apply -f manifests/00-namespace.yaml
kubectl config set-context --current --namespace=day16   # so you can skip -n day16
```

> 💡 Keep `bash scripts/storage-watch.sh` running in a second terminal from Lab 2 on.

---

### Lab 1: emptyDir dies with the Pod

```bash
kubectl apply -f manifests/01-emptydir-pod.yaml
sleep 15
kubectl logs scratch -c reader --tail=3
```

✅ **Expected:** timestamps written by one container, read by the other: **shared** scratch space.

Kill only the writer container (the Pod stays):

```bash
kubectl exec scratch -c writer -- kill 1
sleep 5
kubectl exec scratch -c reader -- wc -l /scratch/log.txt
```

✅ **Expected:** `kubectl get pod scratch` shows `RESTARTS 1` for the writer, and the line count keeps growing from where it was. emptyDir **survived the container restart**.

Now delete the Pod and recreate it:

```bash
kubectl delete pod scratch
kubectl apply -f manifests/01-emptydir-pod.yaml && sleep 8
kubectl exec scratch -c reader -- wc -l /scratch/log.txt
```

✅ **Expected:** back to 1 or 2 lines. **Pod gone = emptyDir gone.**

---

### Lab 2: Your first PVC (dynamic provisioning)

```bash
kubectl apply -f manifests/02-pvc-dynamic.yaml
kubectl get pvc notes-data
kubectl describe pvc notes-data | tail -3
```

✅ **Expected:** `STATUS Pending` with the event `waiting for first consumer to be created before binding`. Not an error: the `standard` class uses `WaitForFirstConsumer`.

Give it a consumer:

```bash
kubectl apply -f manifests/03-writer-pod.yaml
kubectl wait --for=condition=Ready pod/notes-writer --timeout=90s
kubectl get pvc notes-data
kubectl get pv
```

✅ **Expected:** the PVC is now `Bound` to a PV named `pvc-<id>` that **you never wrote**. The provisioner created it, with `RECLAIM POLICY Delete` and `STORAGECLASS standard`.

---

### Lab 3: Data survives the Pod

```bash
sleep 15
kubectl exec notes-writer -- cat /data/notes.txt
kubectl delete pod notes-writer
kubectl apply -f manifests/03-writer-pod.yaml
kubectl wait --for=condition=Ready pod/notes-writer --timeout=90s
kubectl exec notes-writer -- cat /data/notes.txt
```

✅ **Expected:** the old lines are still there, followed by a **second** `--- started` line from the new Pod. 🎉

Where is it really stored? Follow the trail:

```bash
bash scripts/where-is-my-data.sh notes-data
```

✅ **Expected:** PVC → PV → a node name → a folder like `/var/local-path-provisioner/pvc-..._day16_notes-data`, containing `notes.txt`. On a cloud, that last step would be a real disk.

> 🤔 Run `kubectl get pod notes-writer -o wide` a few times after recreating it. It always lands on the **same node**. Why? The PV has a `nodeAffinity`: the data is on that node's disk.

---

### Lab 4: Try to delete a PVC in use

```bash
kubectl delete pvc notes-data --wait=false
kubectl get pvc notes-data
kubectl get pvc notes-data -o jsonpath='{.metadata.finalizers}{"\n"}'
```

✅ **Expected:** `STATUS Terminating`, finalizer `kubernetes.io/pvc-protection`. Kubernetes refuses to pull the disk out from under a running Pod.

Release it:

```bash
kubectl delete pod notes-writer
kubectl get pvc,pv
```

✅ **Expected:** the PVC disappears, **and so does its PV** (reclaim policy `Delete`). The data is gone for good.

---

### Lab 5: Static provisioning (a PV made by hand)

Label one worker node so the PV knows where its data lives:

```bash
NODE=$(kubectl get nodes -o name | grep worker | head -1 | cut -d/ -f2); NODE=${NODE:-$(kubectl get nodes -o jsonpath='{.items[0].metadata.name}')}
kubectl label node $NODE techudaan/storage=yes
kubectl apply -f manifests/04-static-pv.yaml
kubectl get pv manual-pv-500mi
```

✅ **Expected:** `STATUS Available`, `CLAIM` empty, `RECLAIM POLICY Retain`.

Claim it:

```bash
kubectl apply -f manifests/05-static-pvc.yaml
kubectl get pvc manual-claim
kubectl get pv manual-pv-500mi
kubectl get pod manual-user -o wide
```

✅ **Expected:**

- the PVC is `Bound` to `manual-pv-500mi` with capacity **500Mi** (it asked for 300Mi but gets the whole PV)
- the Pod runs on **the labelled node** (the PV's nodeAffinity pulled it there)

```bash
kubectl exec manual-user -- cat /data/hello.txt
docker exec $NODE cat /tmp/techudaan-pv/hello.txt
```

✅ **Expected:** the same file, seen from inside the Pod and directly on the node.

---

### Lab 6: A real database that survives

```bash
kubectl apply -f manifests/06-postgres.yaml
kubectl rollout status deployment/postgres --timeout=180s
```

Create a table and some rows:

```bash
kubectl exec deploy/postgres -- psql -U shop -d shop -c \
  "CREATE TABLE students (name text, course text);
   INSERT INTO students VALUES ('Aarav','Kubernetes'),('Diya','DevOps'),('Kabir','Cloud');"
kubectl exec deploy/postgres -- psql -U shop -d shop -c "SELECT * FROM students;"
```

Now the scary part: delete the Pod.

```bash
kubectl delete pod -l app=postgres
kubectl rollout status deployment/postgres --timeout=180s
kubectl exec deploy/postgres -- psql -U shop -d shop -c "SELECT * FROM students;"
```

✅ **Expected:** a brand-new Pod, and **all 3 students are still there**. That's the whole point of today. 🎯

> 💡 Why `strategy: Recreate`? With the default rolling update, the new Pod would start before the old one stops, and both would want the same RWO disk and the same database files. Recreate stops the old Pod first.

---

### Lab 7: Retain: keep the data after the claim is gone

```bash
kubectl apply -f manifests/07-storageclass-retain.yaml
kubectl wait --for=condition=Ready pod/precious-writer --timeout=90s
PV=$(kubectl get pvc precious-data -o jsonpath='{.spec.volumeName}'); echo $PV
kubectl get pv $PV
```

✅ **Expected:** a PV with `RECLAIM POLICY Retain`.

Delete the Pod **and** the PVC (an "accident"):

```bash
kubectl delete pod precious-writer
kubectl delete pvc precious-data
kubectl get pv $PV
bash scripts/where-is-my-data.sh precious-data 2>/dev/null || echo "(the PVC is gone, but look at the PV)"
```

✅ **Expected:** the PV still exists with `STATUS Released`. The data is still on the node:

```bash
DIR=$(kubectl get pv $PV -o jsonpath='{.spec.hostPath.path}{.spec.local.path}')
NODE=$(kubectl get pv $PV -o jsonpath='{.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions[0].values[0]}')
docker exec $NODE cat $DIR/invoices.txt
```

✅ **Expected:** `invoice #1042: Rs 4,999 paid`. Saved! 😮‍💨

**Recover it** into a new claim: clear the old claim reference, then claim the PV by name:

```bash
kubectl patch pv $PV -p '{"spec":{"claimRef":null}}'
kubectl get pv $PV                                      # Available again
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: recovered-data
  namespace: day16
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: standard-retain
  volumeName: $PV
  resources:
    requests:
      storage: 200Mi
EOF
kubectl get pvc recovered-data
```

✅ **Expected:** `recovered-data` is `Bound` to the same PV. Mount it in any Pod and the invoice is there.

---

### Clean up

PVs are **cluster-wide**: deleting the namespace doesn't remove Retain PVs.

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace day16
kubectl get pv                                          # leftovers with Retain
kubectl delete pv manual-pv-500mi
kubectl delete pv $(kubectl get pv -o jsonpath='{range .items[?(@.spec.storageClassName=="standard-retain")]}{.metadata.name}{" "}{end}')
kubectl delete storageclass standard-retain
kubectl label node $NODE techudaan/storage-
```

> 🧹 Deleting a Retain PV deletes only the Kubernetes object; the folder stays on the node. On a cloud, the disk would stay too (and keep costing money) until you delete it in the console.

---

## 11. Break and Fix

```bash
kubectl apply -f manifests/00-namespace.yaml
```

| # | File | Setup | Symptom |
|---|---|---|---|
| 1 | `01-unknown-storageclass.yaml` | none | PVC and Pod `Pending` forever |
| 2 | `02-rwx-not-supported.yaml` | none | PVC and Pods `Pending`, though the StorageClass exists |
| 3 | `03-too-big-for-pv.yaml` | `manifests/04-static-pv.yaml` applied, PV `Available` | PVC `Pending`, though a `manual` PV is right there |
| 4 | `04-rwo-across-nodes.yaml` | 2+ worker nodes | First Pod runs, the second stays `Pending` |

Your best friend: `kubectl describe pvc <name>` and `kubectl describe pod <name>` → **Events**.

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 Unknown StorageClass.** `kubectl describe pvc fast-data` → `storageclass.storage.k8s.io "fast-ssd" not found`. Check `kubectl get storageclass` and use one that exists (or leave `storageClassName` out to get the default). On a real cluster, ask the platform team which classes exist. PVC specs can't be edited in place, so delete and recreate it.

**#2 ReadWriteMany not supported.** Events show provisioning failing because local-path only supports ReadWriteOnce. **Block storage can't be shared across nodes.** Options:

- change to `ReadWriteOnce` and run 1 replica (or keep replicas on one node)
- use RWX-capable storage (NFS, AWS EFS, Azure Files, Filestore)
- better design: store uploads in **object storage** (S3, Azure Blob, GCS) instead of a shared disk

**#3 Claim too big for the PV.** The PVC asks for 2Gi; the only `manual` PV has 500Mi. A PV binds only if it's **at least** as big as the request. There's no provisioner for class `manual`, so nothing new gets created and it waits. Ask for ≤ 500Mi, or create a bigger PV.

**#4 RWO disk across nodes.** The anti-affinity forces the 2 Pods onto **different nodes**, but the RWO local-path disk lives on **one node** (PV nodeAffinity). The second Pod can't satisfy both rules:

```bash
kubectl describe pod -l app=ha-app | grep -A3 Events
# ... node(s) didn't match pod anti-affinity rules, ... had volume node affinity conflict
```

The lesson: **sharing one RWO disk between replicas isn't high availability.** Real HA for stateful apps means **one disk per replica** with replication at the app level (StatefulSets with `volumeClaimTemplates`, database operators), or RWX storage when the app supports it.

</details>

Clean up: `kubectl delete namespace day16`

---

## 12. Storage Debugging Checklist

| Symptom | Check | Command |
|---|---|---|
| PVC `Pending` | Is the binding mode `WaitForFirstConsumer` and no Pod uses it yet? | `kubectl describe pvc <name>` |
| | Does the StorageClass exist? Is there a default? | `kubectl get storageclass` |
| | Is the provisioner running? | `kubectl get pods -A \| grep -iE "provisioner\|csi"` |
| | Static: is there a matching PV (class, size, access mode)? | `kubectl get pv` |
| Pod `Pending` with a volume | Volume node/zone conflict? Anti-affinity? | `kubectl describe pod <name>` |
| Pod `ContainerCreating` for long | Mount or attach errors (`FailedMount`, `FailedAttachVolume`, `Multi-Attach error`) | `kubectl describe pod <name>`, `kubectl get events` |
| App can't write | Permissions on the volume (the app runs as non-root) | `kubectl exec <pod> -- ls -ld <mountPath>`; look up `fsGroup` |
| PVC stuck `Terminating` | Still used by a Pod (pvc-protection) | `kubectl get pods -o json \| grep claimName` |
| Data gone after delete | Reclaim policy was `Delete` | `kubectl get pv`, then restore from backup |

---

## 13. Commands Cheat Sheet

| Task | Command |
|---|---|
| StorageClasses | `kubectl get storageclass` (short: `sc`) |
| PVs (cluster-wide) | `kubectl get pv` |
| PVCs | `kubectl get pvc` |
| Why is it Pending? | `kubectl describe pvc <name>` |
| Which PV is my PVC on? | `kubectl get pvc <name> -o jsonpath='{.spec.volumeName}'` |
| Who uses this PVC? | `kubectl describe pvc <name> \| grep "Used By"` |
| Change reclaim policy | `kubectl patch pv <pv> -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'` |
| Free a Released PV | `kubectl patch pv <pv> -p '{"spec":{"claimRef":null}}'` |
| Grow a PVC (if allowed) | `kubectl patch pvc <name> -p '{"spec":{"resources":{"requests":{"storage":"2Gi"}}}}'` |
| Disk usage in a Pod | `kubectl exec <pod> -- df -h <mountPath>` |
| Field docs | `kubectl explain pvc.spec` · `kubectl explain pv.spec` |

---

## 14. Quiz and Interview Questions

### Self-check quiz

1. What's the difference between a PV and a PVC? Which one is namespaced?
2. What does a StorageClass do?
3. A PVC on kind stays `Pending` until you create a Pod that uses it. Why?
4. What does ReadWriteOnce really mean?
5. A PVC asks for 300Mi and binds to a 500Mi PV. How much can it use?
6. You delete a PVC whose PV has reclaim policy `Delete`. What happens to the data? And with `Retain`?
7. Why can't you delete a PVC that a running Pod is using?
8. Why does a Postgres Deployment with an RWO volume use `strategy: Recreate`?

<details>
<summary>Answers</summary>

1. A PV is the actual storage (cluster-wide); a PVC is a request for storage (namespaced). Pods use PVCs.
2. It's a recipe for creating PVs on demand: provisioner, parameters, reclaim policy, binding mode, expansion.
3. The `standard` class uses `volumeBindingMode: WaitForFirstConsumer`: the disk is created only once a Pod is scheduled, on that Pod's node.
4. Read-write by **one node** at a time. Several Pods on that node can share it. For exactly one Pod, use ReadWriteOncePod.
5. The whole 500Mi. PVs bind one-to-one.
6. `Delete`: the PV and the underlying disk are deleted, data gone. `Retain`: the PV becomes `Released`, data kept, an admin decides.
7. The `kubernetes.io/pvc-protection` finalizer keeps it until no Pod uses it.
8. A rolling update would start the new Pod while the old one still holds the disk and the database files. Recreate stops the old Pod first.

</details>

### 🎤 Interview questions

- Explain PV, PVC and StorageClass, and how they relate.
- What's the difference between static and dynamic provisioning?
- What are the access modes? Which storage supports ReadWriteMany?
- What does `WaitForFirstConsumer` solve, especially in multi-zone clusters?
- A PVC is stuck in Pending. How do you troubleshoot it?
- How would you protect production data from an accidental `kubectl delete namespace`?
- Why do databases usually run as StatefulSets rather than Deployments?

---

➡️ **Next:** Day 17: StatefulSets: stable names and one disk per replica, for databases and other stateful apps.
