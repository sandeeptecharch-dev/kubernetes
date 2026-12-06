# Day 17: StorageClasses 🗄️

> On Day 16 a PVC said "1Gi please" and a disk appeared. **Who decided what kind of disk?** The StorageClass. Today you design classes like a platform team does: a "menu" of fast, protected and expandable storage, the **default** class, the settings you can never change later, volume expansion, and the real classes you'll meet on AWS, Azure and Google Cloud.

⏱️ **Time:** about 90 minutes · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** intermediate

🏠 [Course home](../README.md) · ⬅️ [Day 16: PV & PVC](../module-16-pv-pvc/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: "just give me a disk" isn't enough](#1-the-problem-just-give-me-a-disk-isnt-enough)
2. [A StorageClass is a menu item](#2-a-storageclass-is-a-menu-item)
3. [Every field explained](#3-every-field-explained)
4. [The default StorageClass](#4-the-default-storageclass)
5. [Three ways a PVC picks a class](#5-three-ways-a-pvc-picks-a-class)
6. [volumeBindingMode and zones](#6-volumebindingmode-and-zones)
7. [Volume expansion](#7-volume-expansion)
8. [What you can and can't change](#8-what-you-can-and-cant-change)
9. [StorageClasses on AWS, Azure and GCP](#9-storageclasses-on-aws-azure-and-gcp)
10. [Designing a class menu for a company](#10-designing-a-class-menu-for-a-company)
11. [Hands-on labs](#11-hands-on-labs)
12. [Break and fix](#12-break-and-fix)
13. [Commands cheat sheet](#13-commands-cheat-sheet)
14. [Quiz and interview questions](#14-quiz-and-interview-questions)

---

## Files in This Folder

```
module-17-storageclasses/
├── README.md                          ← you are here
├── manifests/
│   ├── 00-namespace.yaml              ← namespace "day17"
│   ├── 01-storageclasses.yaml         ← a menu: techudaan-fast, -keep, -expandable
│   ├── 02-pvcs-per-class.yaml         ← one PVC per class + a Pod using all three
│   └── 03-default-class-pvcs.yaml     ← no class field vs a named class vs ""
├── cloud-examples/                    ← ⚠️ for reading, NOT for kind
│   ├── README.md
│   ├── aws-ebs-gp3.yaml · aws-efs.yaml
│   ├── azure-disk-premium.yaml · azure-files.yaml
│   └── gke-pd-balanced.yaml · gke-pd-ssd-regional.yaml
├── broken/                            ← 4 StorageClass mistakes (section 12)
│   ├── 01-provisioner-typo.yaml
│   ├── 02-immediate-local-disk.yaml
│   ├── 03-resize-not-allowed.yaml
│   └── 04-change-reclaim-policy.yaml
└── scripts/
    ├── sc-report.sh                   ← every class, its settings, default flag, PV count
    └── set-default-class.sh           ← make exactly one class the default
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-17-storageclasses`

> ⚠️ StorageClasses are **cluster-wide**, and Lab 3 changes the **default** class. Use your own kind cluster, and run the cleanup at the end.

---

## 1. The Problem: "Just Give Me a Disk" Isn't Enough

Different data needs very different disks:

| Data | Needs | Wrong choice costs you |
|---|---|---|
| Payments database | Fast SSD, encrypted, **never** deleted by accident | Lost money and customer trust |
| Build cache | Cheap, fast, fine to lose | Paying premium-SSD prices for junk |
| Shared uploads for 5 web Pods | Many nodes reading and writing (RWX) | Pods stuck Pending (Day 16, Broken #2) |
| Analytics archive | Big and cheap, speed doesn't matter | A huge cloud bill |

App developers shouldn't need to know AWS disk types or Azure SKUs. They should pick from a short, clearly named list. **That list is your StorageClasses.**

---

## 2. A StorageClass Is a Menu Item

### 🍽️ Think of a restaurant menu

| Restaurant | Kubernetes |
|---|---|
| The menu | `kubectl get storageclass` |
| A dish: "Paneer tikka, medium spicy" | A StorageClass: `fast-ssd`, `standard`, `retain` |
| The recipe card in the kitchen | `provisioner` + `parameters` |
| "Today's special" (what you get if you don't choose) | The **default** class |
| Your order: "one paneer tikka, large" | A **PVC**: class + size + access mode |
| The chef who cooks it | The provisioner / CSI driver |
| The dish on your table | The **PV** |
| "Pack the leftovers" vs "clear the table" | `reclaimPolicy: Retain` vs `Delete` |

The customer orders by name. The kitchen decides how. Change the recipe and new orders change; dishes already served don't.

---

## 3. Every Field Explained

```yaml
apiVersion: storage.k8s.io/v1
kind: StorageClass
metadata:
  name: techudaan-keep                      # the name PVCs ask for
  annotations:
    storageclass.kubernetes.io/is-default-class: "false"
provisioner: rancher.io/local-path          # WHO creates disks
parameters: {}                              # HOW: provisioner-specific settings
reclaimPolicy: Retain                       # AFTER: what happens on PVC delete
volumeBindingMode: WaitForFirstConsumer     # WHEN: create now, or when a Pod lands
allowVolumeExpansion: false                 # can PVCs ask to grow?
mountOptions: []                            # extra options for mounting (driver-specific)
allowedTopologies: []                       # restrict to certain zones/regions
```

| Field | Default | Notes |
|---|---|---|
| `provisioner` | (required) | The driver's name. **A typo here gives no error**, just Pending PVCs forever ([Broken #1](#12-break-and-fix)) |
| `parameters` | none | Disk type, IOPS, encryption, file system… Each driver has its own keys |
| `reclaimPolicy` | `Delete` | `Delete` or `Retain`. Copied onto each PV it creates |
| `volumeBindingMode` | `Immediate` | `Immediate` or `WaitForFirstConsumer` (section 6) |
| `allowVolumeExpansion` | `false` | Lets users edit a PVC to a bigger size (section 7) |
| `mountOptions` | none | e.g. `nfsvers=4.1`, file permissions for Azure Files. Bad options make mounts fail |
| `allowedTopologies` | none | e.g. "only create disks in zones `ap-south-1a` and `ap-south-1b`" |

> 💡 Add a description annotation and labels to your classes (see `01-storageclasses.yaml`). `kubectl describe sc` then tells app teams what each one is for.

---

## 4. The Default StorageClass

One class can be marked as the **default** with an annotation:

```yaml
metadata:
  annotations:
    storageclass.kubernetes.io/is-default-class: "true"
```

`kubectl get sc` shows it with `(default)` after its name. PVCs that **don't mention** a class get it.

| Situation | What happens |
|---|---|
| Exactly one default | ✅ PVCs without a class use it |
| **No** default | PVCs without a class wait. If a default is added later, Kubernetes assigns it to them |
| **Two or more** defaults | Kubernetes uses the **most recently created** one. Confusing; keep exactly one |

Change the default safely (one script does all of this: `scripts/set-default-class.sh`):

```bash
kubectl annotate sc standard storageclass.kubernetes.io/is-default-class=false --overwrite
kubectl annotate sc techudaan-fast storageclass.kubernetes.io/is-default-class=true --overwrite
```

> ⚠️ Changing the default affects **new** PVCs only. Existing PVCs and PVs keep their class.

> ☁️ Managed clusters come with their own defaults: AKS has `managed-csi`, GKE has `standard-rwo`. Recent EKS versions may have **no** default class until you create one. Always run `kubectl get sc` on a new cluster.

---

## 5. Three Ways a PVC Picks a Class

This trips up almost everyone:

| PVC says | Meaning | Gets |
|---|---|---|
| *(no `storageClassName` field)* | "I don't care" | The **default** class |
| `storageClassName: techudaan-keep` | "Exactly this one" | That class (Pending if it doesn't exist) |
| `storageClassName: ""` | "**No class**, no dynamic provisioning" | Only a hand-made PV that also has no class. Otherwise **Pending forever** |

`""` (empty string) and "field left out" look similar in YAML but mean opposite things. You'll see both in [Lab 4](#lab-4-default-vs-named-vs-empty-class).

---

## 6. volumeBindingMode and Zones

| Mode | Disk is created | Good for |
|---|---|---|
| `Immediate` | As soon as the PVC is created | Storage reachable from **everywhere** (NFS, EFS, Azure Files) |
| `WaitForFirstConsumer` | When a **Pod** using the PVC is scheduled, on/near **its** node | Anything **zonal or node-local**: cloud block disks, local disks |

Why it matters, on a cloud with 3 zones:

```
Immediate:            PVC created → disk created in zone A (random)
                      Pod scheduled → only zone C has free CPU
                      ❌ Pod can't use a zone-A disk → stuck Pending

WaitForFirstConsumer: Pod scheduled → zone C
                      → disk created in zone C ✅
```

For node-local storage (like kind's local-path), `Immediate` doesn't even work: the provisioner can't pick a node without a Pod ([Broken #2](#12-break-and-fix)).

> 💡 Rule of thumb: **block disks → WaitForFirstConsumer. Shared file systems → Immediate is fine.**

---

## 7. Volume Expansion

Your database disk is 90% full. With `allowVolumeExpansion: true`:

```bash
kubectl patch pvc orders-db -p '{"spec":{"resources":{"requests":{"storage":"20Gi"}}}}'
```

| Step | Who |
|---|---|
| 1. You raise the PVC's `storage` request | You |
| 2. The API server checks the class allows expansion | Kubernetes |
| 3. The driver grows the **disk** (cloud API call) | The CSI driver's resizer |
| 4. The **file system** is grown, sometimes needing a Pod restart | The kubelet + driver |
| 5. `status.capacity` shows the new size | Kubernetes |

| Fact | Detail |
|---|---|
| Only **growing** | You can't shrink a PVC |
| Class must allow it | Otherwise the patch is **rejected** ([Broken #3](#12-break-and-fix)) |
| The **driver** must support it | `allowVolumeExpansion: true` only lets you *ask*. kind's local-path has no resizer, so nothing happens ([Lab 5](#lab-5-volume-expansion-allowed-vs-actually-done)) |
| Cloud drivers | EBS, Azure Disk and GCE PD all support it. There may be limits, like one resize every few hours on AWS |

> 💡 Turn on `allowVolumeExpansion` from day one on real clusters. You can't add it to existing PVs without the class allowing it.

---

## 8. What You Can and Can't Change

Most of a StorageClass is **immutable** once created:

| Field | Can you change it? |
|---|---|
| `provisioner` | ❌ No |
| `parameters` | ❌ No |
| `reclaimPolicy` | ❌ No ([Broken #4](#12-break-and-fix)) |
| `volumeBindingMode` | ❌ No |
| `allowVolumeExpansion` | ✅ Yes |
| Labels and annotations (including the default flag) | ✅ Yes |

To "change" an immutable field: **delete the class and create it again** with the same name. That's safe for existing volumes:

- existing PVs keep the settings they were created with (their own `reclaimPolicy` field)
- existing PVCs keep working
- only **new** PVCs get the new settings

To change the reclaim policy of a volume that **already exists**, patch the **PV** (Day 16):

```bash
kubectl patch pv <pv-name> -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'
```

---

## 9. StorageClasses on AWS, Azure and GCP

On a cloud, the provisioner is a **CSI driver** that calls the cloud's disk API:

| Cloud | Block disk (RWO) driver | Typical parameters | Shared (RWX) driver |
|---|---|---|---|
| **AWS EKS** | `ebs.csi.aws.com` | `type: gp3`, `iops`, `throughput`, `encrypted`, `kmsKeyId` | `efs.csi.aws.com` (EFS) |
| **Azure AKS** | `disk.csi.azure.com` | `skuName: StandardSSD_LRS` / `Premium_LRS` / `PremiumV2_LRS` | `file.csi.azure.com` (Azure Files) |
| **Google GKE** | `pd.csi.storage.gke.io` | `type: pd-balanced` / `pd-ssd` / `hyperdisk-balanced`, `replication-type: regional-pd` | `filestore.csi.storage.gke.io` (Filestore) |
| **On-prem** | Rook-Ceph, Longhorn, vendor drivers | varies | CephFS, NFS |

Complete, commented examples are in [`cloud-examples/`](cloud-examples/). Read them; don't apply them on kind.

```bash
kubectl get csidriver            # which drivers does this cluster have?
```

> 💰 **Cost tips:** premium disks can cost several times more than standard ones per GB-month. Many teams default to a balanced/standard SSD class and offer premium only on request. Leftover `Retain` disks keep costing money until someone deletes them.

> 🔐 **Encryption:** major clouds encrypt disks at rest by default; classes can add your **own** key (e.g. `kmsKeyId` on AWS) for compliance.

---

## 10. Designing a Class Menu for a Company

A good platform team offers a **small** menu with clear names:

| Class | Backed by (AWS example) | Reclaim | Expand | For |
|---|---|---|---|---|
| `standard` ⭐ default | gp3, encrypted | Delete | ✅ | Most apps, dev and test |
| `fast` | io2 / high-IOPS gp3 | Delete | ✅ | Busy databases, search indexes |
| `protected` | gp3, encrypted, own KMS key | **Retain** | ✅ | Production databases, anything regulated |
| `shared` | EFS | Delete | ✅ | Uploads shared by many Pods (RWX) |

Rules of thumb:

1. **Exactly one default**, and make it the safe, affordable choice
2. Name classes by **purpose** (`protected`), not vendor details (`io2-16k-iops`)
3. `WaitForFirstConsumer` for block storage, always
4. `allowVolumeExpansion: true` everywhere the driver supports it
5. Describe each class in an annotation; document the menu for app teams
6. Only cluster admins should create StorageClasses (RBAC); they decide what costs money

---

## 11. Hands-on Labs

### Before you start

```bash
kubectl get storageclass                   # kind: "standard (default)"
kubectl apply -f manifests/00-namespace.yaml
kubectl config set-context --current --namespace=day17   # so you can skip -n day17
```

---

### Lab 1: Read the menu

```bash
kubectl get storageclass
kubectl describe storageclass standard
kubectl get storageclass standard -o yaml
bash scripts/sc-report.sh
```

✅ **Expected:** one class, `standard (default)`, provisioner `rancher.io/local-path`, `Delete`, `WaitForFirstConsumer`, no expansion. The report confirms: `✅ Default class: standard`.

Check which storage drivers the cluster has:

```bash
kubectl get csidriver
kubectl get pods -n local-path-storage
```

✅ **Expected:** kind's local-path provisioner runs as a normal Deployment. (It isn't a CSI driver, so `csidriver` may list nothing.) On a cloud you'd see `ebs.csi.aws.com` or similar.

---

### Lab 2: Build your own menu

```bash
kubectl apply -f manifests/01-storageclasses.yaml
bash scripts/sc-report.sh
kubectl describe sc techudaan-keep | grep -i description
```

✅ **Expected:** 4 classes. `techudaan-keep` has `Retain`, `techudaan-expandable` has expansion `yes`.

Order one disk from each:

```bash
kubectl apply -f manifests/02-pvcs-per-class.yaml
kubectl wait --for=condition=Ready pod/shop-app --timeout=120s
kubectl get pvc
kubectl get pv -o custom-columns=PV:.metadata.name,CLASS:.spec.storageClassName,RECLAIM:.spec.persistentVolumeReclaimPolicy,CLAIM:.spec.claimRef.name
```

✅ **Expected:** 3 PVCs `Bound`. Each PV carries its class's reclaim policy: `orders-db` → `Retain`, the others → `Delete`.

---

### Lab 3: Change the default class

```bash
bash scripts/set-default-class.sh techudaan-fast
bash scripts/sc-report.sh
```

✅ **Expected:** `techudaan-fast (default)`, and `standard` is no longer the default.

Now make a mess on purpose: **two** defaults.

```bash
kubectl annotate sc techudaan-keep storageclass.kubernetes.io/is-default-class=true --overwrite
bash scripts/sc-report.sh
```

✅ **Expected:** a warning about 2 defaults. Kubernetes would use the **newest** one. Fix it:

```bash
bash scripts/set-default-class.sh techudaan-fast
```

---

### Lab 4: Default vs named vs empty class

With `techudaan-fast` as the default:

```bash
kubectl apply -f manifests/03-default-class-pvcs.yaml
kubectl wait --for=condition=Ready pod/class-tester --timeout=120s
kubectl get pvc no-class-field named-class empty-class -o custom-columns=PVC:.metadata.name,CLASS:.spec.storageClassName,STATUS:.status.phase
```

✅ **Expected:**

| PVC | CLASS | STATUS |
|---|---|---|
| `no-class-field` | `techudaan-fast` (filled in with the default!) | Bound |
| `named-class` | `techudaan-keep` | Bound |
| `empty-class` | *(empty)* | **Pending** |

```bash
kubectl describe pvc empty-class | tail -3
```

✅ **Expected:** it's waiting for a hand-made PV with no class. `""` switched dynamic provisioning **off**.

---

### Lab 5: Volume expansion: allowed vs actually done

Try to grow a PVC whose class **doesn't** allow it:

```bash
kubectl patch pvc cache-data -p '{"spec":{"resources":{"requests":{"storage":"500Mi"}}}}'
```

✅ **Expected:** rejected: *only dynamically provisioned pvc can be resized and the storageclass that provisions the pvc must support resize*.

Now one whose class **does** allow it:

```bash
kubectl patch pvc uploads -p '{"spec":{"resources":{"requests":{"storage":"600Mi"}}}}'
kubectl get pvc uploads -o jsonpath='requested: {.spec.resources.requests.storage}   actual: {.status.capacity.storage}{"\n"}'
```

✅ **Expected:** the API **accepts** it (requested `600Mi`), but the actual capacity stays `300Mi`. kind's local-path has no resizer, so nobody acts on the request.

> 🎓 **Lesson:** `allowVolumeExpansion` is permission to **ask**. The **driver** must be able to do it. On EKS, AKS or GKE, the same patch grows a real disk within minutes.

Bonus: check the "size" inside the Pod:

```bash
kubectl exec shop-app -- df -h /uploads
```

✅ **Expected:** it shows the size of the **node's** whole disk, not 300Mi. local-path is just a folder and doesn't enforce sizes. Real cloud disks do.

---

### Lab 6: The immutable fields

```bash
kubectl patch sc techudaan-fast -p '{"reclaimPolicy":"Retain"}'
kubectl patch sc techudaan-fast -p '{"allowVolumeExpansion":true}'
```

✅ **Expected:** the first fails (`updates to reclaimPolicy are forbidden`); the second works. Turn it back off:

```bash
kubectl patch sc techudaan-fast -p '{"allowVolumeExpansion":false}'
```

Recreate a class and prove existing volumes don't care:

```bash
kubectl get pv -o custom-columns=PV:.metadata.name,CLASS:.spec.storageClassName,RECLAIM:.spec.persistentVolumeReclaimPolicy
kubectl delete sc techudaan-keep
kubectl get pvc orders-db                          # still Bound
kubectl exec shop-app -- cat /db/orders.txt        # still readable
kubectl apply -f manifests/01-storageclasses.yaml  # recreate it
```

✅ **Expected:** deleting the class doesn't touch the PVC, the PV or the data. A class only matters when **new** disks are created.

---

### Clean up

```bash
bash scripts/set-default-class.sh standard          # restore kind's default!
kubectl config set-context --current --namespace=default
kubectl delete namespace day17
kubectl delete pv $(kubectl get pv -o jsonpath='{range .items[?(@.spec.storageClassName=="techudaan-keep")]}{.metadata.name}{" "}{end}') 2>/dev/null
kubectl delete sc techudaan-fast techudaan-keep techudaan-expandable techudaan-typo techudaan-immediate --ignore-not-found
bash scripts/sc-report.sh
```

✅ **Expected:** back to just `standard (default)`.

---

## 12. Break and Fix

```bash
kubectl apply -f manifests/00-namespace.yaml -f manifests/01-storageclasses.yaml
```

| # | File | Symptom |
|---|---|---|
| 1 | `01-provisioner-typo.yaml` | PVC and Pod `Pending`; the class exists; no error on apply |
| 2 | `02-immediate-local-disk.yaml` | PVC `Pending` with `ProvisioningFailed` events |
| 3 | `03-resize-not-allowed.yaml` | Follow the steps in the file: the resize patch is rejected |
| 4 | `04-change-reclaim-policy.yaml` | `kubectl apply` fails |

Your tools: `kubectl describe pvc <name>` (Events), `kubectl get sc <name> -o yaml`, `kubectl get pods -n local-path-storage`.

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 Provisioner typo.** `rancher.io/localpath` instead of `rancher.io/local-path`. Kubernetes accepts **any** provisioner name, because drivers are plugins it can't know in advance. Nothing is listening for that name, so:

```bash
kubectl describe pvc typo-data   # waiting for a volume to be created either by the external provisioner "rancher.io/localpath" or manually...
```

Fix: the provisioner is immutable, so delete the class, fix the name, recreate it, and recreate the PVC. Compare with a working class: `kubectl get sc standard -o jsonpath='{.provisioner}'`.

**#2 Immediate binding on node-local storage.** local-path creates a folder **on a node**, and with `Immediate` there's no Pod yet, so no node to choose. Events show provisioning failing because no node was selected. Use `WaitForFirstConsumer` (delete and recreate the class). The same idea on clouds: zonal disks with `Immediate` can land in the wrong zone.

**#3 Resize not allowed.** `techudaan-fast` doesn't have `allowVolumeExpansion: true`, so the API rejects the patch. `allowVolumeExpansion` **is** changeable:

```bash
kubectl patch sc techudaan-fast -p '{"allowVolumeExpansion":true}'
```

Then the patch is accepted. (On kind it still won't actually grow; see Lab 5. On a cloud it would.)

**#4 Changing reclaimPolicy.** `reclaimPolicy` is immutable: `updates to reclaimPolicy are forbidden`. Options:

- for **new** volumes: delete and recreate the class with `Retain` (existing PVs are unaffected)
- for **existing** volumes: patch each **PV**'s `persistentVolumeReclaimPolicy`
- often better: keep `techudaan-fast` as is and use the separate `techudaan-keep` class for data you must keep

</details>

---

## 13. Commands Cheat Sheet

| Task | Command |
|---|---|
| List classes | `kubectl get storageclass` (short: `sc`) |
| Full details | `kubectl describe sc <name>` · `kubectl get sc <name> -o yaml` |
| Which is default? | `kubectl get sc` → look for `(default)` |
| Set the default | `kubectl annotate sc <name> storageclass.kubernetes.io/is-default-class=true --overwrite` |
| Unset a default | `... is-default-class=false --overwrite` |
| Allow expansion | `kubectl patch sc <name> -p '{"allowVolumeExpansion":true}'` |
| Grow a PVC | `kubectl patch pvc <name> -p '{"spec":{"resources":{"requests":{"storage":"20Gi"}}}}'` |
| Installed CSI drivers | `kubectl get csidriver` |
| PVs per class | `kubectl get pv -o custom-columns=PV:.metadata.name,CLASS:.spec.storageClassName` |
| Change an existing PV's policy | `kubectl patch pv <pv> -p '{"spec":{"persistentVolumeReclaimPolicy":"Retain"}}'` |
| Field docs | `kubectl explain storageclass` |

---

## 14. Quiz and Interview Questions

### Self-check quiz

1. What does a StorageClass decide that a PVC doesn't?
2. A PVC has no `storageClassName`. What class does it get?
3. What does `storageClassName: ""` mean?
4. Two classes are marked as default. What happens?
5. Why use `WaitForFirstConsumer` for cloud block disks?
6. You set `allowVolumeExpansion: true` on kind and grow a PVC. Why doesn't the capacity change?
7. Can you change a class's `reclaimPolicy`? What do you do instead?
8. You delete a StorageClass. What happens to PVCs created from it?

<details>
<summary>Answers</summary>

1. Which provisioner and disk type (parameters), the reclaim policy, when the disk is created (binding mode), and whether it can grow.
2. The cluster's default class (filled in at creation, or later if a default appears).
3. No class: no dynamic provisioning. It only binds to a pre-made PV that also has no class.
4. Kubernetes uses the most recently created one. Keep exactly one.
5. So the disk is created in the zone (or on the node) where the Pod is actually scheduled.
6. The class allows the request, but kind's local-path provisioner can't resize. The driver must support expansion.
7. No, it's immutable. Recreate the class for new volumes, and patch existing PVs' `persistentVolumeReclaimPolicy`.
8. Nothing. Existing PVCs and PVs keep working; only new PVCs from that class can't be provisioned.

</details>

### 🎤 Interview questions

- What is a StorageClass and why do we need it, if PVCs already exist?
- How do you change the default StorageClass in a cluster? What happens to existing PVCs?
- Explain `Immediate` vs `WaitForFirstConsumer`. When does `Immediate` cause problems?
- How do you grow a database's volume in production without downtime? What has to support it?
- Design a set of StorageClasses for a company running on AWS (or Azure / GCP). What would you name them and why?
- Someone ran `kubectl delete namespace` and data disappeared. Which StorageClass settings would have prevented it?
- What is a CSI driver?

---

➡️ **Next:** Day 18: StatefulSets: stable names and one disk per replica, for databases and other stateful apps.
