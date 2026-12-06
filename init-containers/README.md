# Day 23: Init Containers 🚦

> Your app starts in 2 seconds; the database needs 20. The app crashes, restarts, crashes again. Or the app needs a config file built from a template, a page downloaded, a folder prepared, **before** it can start. Stuffing all that into the app image makes it big and risky. **Init containers** run first, one by one, and the app starts only when every one of them has succeeded. Today: how they work, what they're great at, what goes wrong, and how they differ from **native sidecars**.

⏱️ **Time:** about 90 minutes · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** intermediate

🏠 [Course home](../README.md) · ⬅️ [Day 22: Jobs & CronJobs](../module-22-jobs-cronjobs/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: the app starts too early](#1-the-problem-the-app-starts-too-early)
2. [What an init container is](#2-what-an-init-container-is)
3. [The rules](#3-the-rules)
4. [Reading the Pod status](#4-reading-the-pod-status)
5. [Sharing work with the app: volumes](#5-sharing-work-with-the-app-volumes)
6. [Six real-world uses](#6-six-real-world-uses)
7. [Init containers can run again: be idempotent](#7-init-containers-can-run-again-be-idempotent)
8. [Init container vs native sidecar vs Job](#8-init-container-vs-native-sidecar-vs-job)
9. [Hands-on labs](#9-hands-on-labs)
10. [Break and fix](#10-break-and-fix)
11. [Commands cheat sheet](#11-commands-cheat-sheet)
12. [Quiz and interview questions](#12-quiz-and-interview-questions)

---

## Files in This Folder

```
module-23-init-containers/
├── README.md                          ← you are here
├── manifests/
│   ├── 00-namespace.yaml              ← namespace "day23"
│   ├── 01-first-init.yaml             ← init builds a web page, nginx serves it
│   ├── 02-sequence.yaml               ← 3 init containers, one after another
│   ├── 03-wait-for-db.yaml            ← app waits until the "db" Service exists
│   ├── 04-db.yaml                     ← the dependency it's waiting for
│   ├── 05-failing-init.yaml           ← a failing init: retried vs Pod Failed
│   ├── 06-render-config.yaml          ← config file from a template + a Secret
│   ├── 07-runs-again.yaml             ← proof that init runs on every Pod start
│   └── 08-native-sidecar.yaml         ← init containers + a native sidecar together
├── broken/                            ← 4 init container mysteries (section 10)
│   ├── 01-wrong-order.yaml
│   ├── 02-no-shared-volume.yaml
│   ├── 03-stuck-init.yaml
│   └── 04-wait-forever.yaml
└── scripts/
    └── init-watch.sh                  ← live view: Pods + the state of each init container
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-23-init-containers`

---

## 1. The Problem: the App Starts Too Early

You deploy an API and its database together:

```
00:00  db Pod starts (needs ~20s to be ready)
00:02  api Pod starts → "connection refused" → exits
00:03  restart → "connection refused" → exits
00:05  restart → ... CrashLoopBackOff 😵   (backoff grows: 10s, 20s, 40s...)
00:20  db is ready, but the api is now waiting 40s before its next try
```

And many apps need **setup** before they start:

- render a config file from a template
- download files or clone a Git repo
- wait for a database, a cache or another service
- create folders, fix permissions, run a one-time check

You could add all that logic to the app image. But then the image needs `curl`, `git`, `sed`, extra permissions, maybe secrets it doesn't otherwise need. Bigger image, bigger attack surface, mixed responsibilities.

### 🍳 Think of a restaurant kitchen

| Kitchen | Pod |
|---|---|
| Morning prep: chop vegetables, make sauces, preheat ovens | **Init containers** |
| Prep happens in a fixed order: you can't make the gravy before chopping onions | They run **one by one, in order** |
| Service opens only when **all** prep is done | The app starts only after **every** init container succeeds |
| If the gas is off, prep stops and is retried; no customers are seated | A failing init blocks the app and is retried |
| The prep cook's knives and tools stay in the prep room | The init image's tools aren't in the app image |
| Prepped ingredients wait on the shared counter | A shared **volume** |
| A dishwasher who works **all through** service | A **native sidecar** |

---

## 2. What an Init Container Is

An **init container** is a container in a Pod that runs **before** the regular containers, **to completion**:

```yaml
spec:
  initContainers:                 # run first, in order, each must exit 0
    - name: build-page
      image: busybox:1.36
      command: ["sh", "-c", "echo '<h1>Hi</h1>' > /work/index.html"]
      volumeMounts: [{ name: site, mountPath: /work }]
  containers:                     # start only after ALL init containers succeeded
    - name: web
      image: nginx:1.27-alpine
      volumeMounts: [{ name: site, mountPath: /usr/share/nginx/html }]
  volumes:
    - name: site
      emptyDir: {}
```

```
Pod scheduled
   │
   ▼
[init 1] ──exit 0──▶ [init 2] ──exit 0──▶ [init 3] ──exit 0──▶ [app containers start]
   │ exit ≠ 0                                                     (all together)
   ▼
retried (or Pod fails if restartPolicy: Never)
```

---

## 3. The Rules

| Rule | Detail |
|---|---|
| **In order, one at a time** | Init 2 starts only after init 1 exited with 0 |
| **Must finish** | An init container that never exits blocks the Pod **forever** ([Broken #3](#10-break-and-fix)) |
| **Failure** | Retried with backoff (Pod `restartPolicy: Always`/`OnFailure`), or the whole Pod fails (`Never`) |
| **Own image** | Each can use a different image with its own tools |
| **Same Pod** | Same network (`localhost`), can share volumes, same ServiceAccount |
| **No probes** | Regular init containers can't have liveness/readiness/startup probes (they must just finish) |
| **Resources** | The Pod reserves the **bigger** of: the largest init container's request, or the sum of the app containers' requests (they never run at the same time) |
| **Changing them** | In a Deployment, changing an init container (image, command) changes the template, so Pods are replaced (Day 9) |

---

## 4. Reading the Pod Status

```bash
kubectl get pods
```

| STATUS | Meaning |
|---|---|
| `Init:0/3` | 0 of 3 init containers done; the first one is running |
| `Init:2/3` | 2 done, the 3rd is running |
| `Init:Error` | An init container just failed |
| `Init:CrashLoopBackOff` | It keeps failing; Kubernetes waits longer between retries |
| `PodInitializing` | All init containers done; the app containers are starting |
| `Running` | The app is running |

Debugging an init container is just like any container, with `-c`:

```bash
kubectl logs <pod> -c <init-container-name>
kubectl describe pod <pod>          # see "Init Containers:" → State, Exit Code, Reason
```

---

## 5. Sharing Work with the App: Volumes

Init containers and app containers **don't share a filesystem**: each has its own image. Anything an init container produces must go into a **shared volume** ([Broken #2](#10-break-and-fix)).

| Volume | Use |
|---|---|
| `emptyDir` | Most common: generated files, downloaded content. Lives as long as the Pod |
| `emptyDir: {medium: Memory}` | Same, but in RAM: good for rendered files containing secrets |
| A PVC (Day 16) | When the result must survive Pod restarts |
| `configMap` / `secret` (Day 12) | Read-only **inputs** for the init container (e.g. a template) |

---

## 6. Six Real-World Uses

| Use | Example | Lab |
|---|---|---|
| ⏳ **Wait for a dependency** | `until nslookup db; do sleep 3; done` | [Lab 3](#lab-3-wait-for-a-dependency) |
| 🧩 **Render config** | Fill a template with values and secrets | [Lab 5](#lab-5-render-a-config-file) |
| 📥 **Fetch content** | Download a model, clone a Git repo, copy static files | [Lab 1](#lab-1-your-first-init-container) |
| 🔐 **Prepare permissions** | `chown` a volume so a non-root app can write to it (or use the Pod's `fsGroup`) | |
| 🗄️ **Schema migration** | Run DB migrations before the new version starts | (see the warning below) |
| ✅ **Pre-flight checks** | Refuse to start if a required license file or setting is missing | |

> ⚠️ **Migrations in init containers:** with 5 replicas, 5 Pods all try to migrate at once. Many teams prefer a **Job** (Day 22) run once by the release pipeline, or migration tools with built-in locking.

> 💡 **Waiting isn't a replacement for retries.** The database can still go down **after** the app started. Apps should still retry connections; the init container just avoids a noisy start-up.

---

## 7. Init Containers Can Run Again: Be Idempotent

Init containers run **every time the Pod starts**. That includes:

- a new Pod from a rollout or a scale-up
- a Pod recreated after node failure, eviction or `kubectl delete pod`
- sometimes, the whole Pod restarting on the same node

(Restarting only an **app** container doesn't re-run init containers.)

So every init step must be **idempotent**: safe to run twice.

| ❌ Not idempotent | ✅ Idempotent |
|---|---|
| `INSERT INTO courses VALUES (...)` | `INSERT ... ON CONFLICT DO NOTHING` |
| `echo line >> config` (appends again) | `echo line > config` (overwrites) |
| `mkdir /data/app` (fails if it exists) | `mkdir -p /data/app` |
| "Register this node" with no check | "Register if not already registered" |

You'll see a non-idempotent init run again and again in [Lab 6](#lab-6-init-runs-again-idempotency).

---

## 8. Init Container vs Native Sidecar vs Job

| | Init container | Native sidecar | Job (Day 22) |
|---|---|---|---|
| Declared as | `initContainers:` | `initContainers:` with `restartPolicy: Always` | Its own object |
| Runs | **Before** the app, **once** per Pod start | **Alongside** the app, the whole time | Separately, until N completions |
| Must exit? | ✅ Yes | ❌ No, it keeps running | ✅ Yes |
| Order | Strict, one by one | Starts before later init containers and the app; stops after the app | — |
| Probes | ❌ | ✅ | ✅ (on its Pods) |
| Examples | Wait for DB, render config | Log shipper, proxy, secret refresher | Migration, backup, batch work |

The trick to remember: **same `initContainers` list, one field decides**. Without `restartPolicy: Always` it must finish; with it, it's a long-running sidecar ([Lab 7](#lab-7-init-containers-and-a-native-sidecar-together)).

---

## 9. Hands-on Labs

### Before you start

```bash
kubectl apply -f manifests/00-namespace.yaml
kubectl config set-context --current --namespace=day23   # so you can skip -n day23
```

> 💡 Keep `bash scripts/init-watch.sh` running in a second terminal.

---

### Lab 1: Your first init container

```bash
kubectl apply -f manifests/01-first-init.yaml
kubectl get pod welcome -w            # Ctrl+C when Running
```

✅ **Expected:** `Init:0/1` for ~5 seconds → `PodInitializing` → `Running`.

```bash
kubectl logs welcome -c build-page
kubectl exec welcome -c web -- wget -qO- localhost
```

✅ **Expected:** the init log (`Building the welcome page... Done.`) and **your** page, built by the init container, served by nginx. The nginx image was never changed.

```bash
kubectl describe pod welcome | sed -n '/Init Containers:/,/Containers:/p' | grep -E "build-page|State|Reason|Exit Code"
```

✅ **Expected:** `State: Terminated, Reason: Completed, Exit Code: 0`. It's done its job and is no longer running.

---

### Lab 2: One at a time, in order

```bash
kubectl apply -f manifests/02-sequence.yaml
kubectl get pod rocket -w             # Ctrl+C when Running
```

✅ **Expected:** `Init:0/3` → `Init:1/3` → `Init:2/3` → `PodInitializing` → `Running`, about 6 seconds per step.

```bash
kubectl logs rocket -c launch
```

✅ **Expected:** `🚀 Launched! Checklist:` followed by `fuel`, `checks`, `countdown`, **in that order**.

---

### Lab 3: Wait for a dependency

Deploy the app **before** its database exists:

```bash
kubectl apply -f manifests/03-wait-for-db.yaml
sleep 10
kubectl get pods -l app=orders-api
kubectl logs -l app=orders-api -c wait-for-db --tail=2
```

✅ **Expected:** both Pods in `Init:0/1`, **not** CrashLoopBackOff. The logs say `waiting for db...` every 3 seconds. The app container hasn't even been started.

Now bring up the database:

```bash
kubectl apply -f manifests/04-db.yaml
kubectl rollout status deployment/orders-api
kubectl logs -l app=orders-api -c api
```

✅ **Expected:** within seconds, `db is resolvable, starting the app`, then `orders-api started and connected to db`. Clean start, no crash loop.

---

### Lab 4: When an init container fails

```bash
kubectl apply -f manifests/05-failing-init.yaml
sleep 45
kubectl get pods bad-download bad-download-x
```

✅ **Expected:**

| Pod | STATUS | Why |
|---|---|---|
| `bad-download` | `Init:CrashLoopBackOff`, with restarts | `restartPolicy: Always`: the init is retried with growing delays |
| `bad-download-x` | `Init:Error` (Pod phase `Failed`) | `restartPolicy: Never`: no retry, the Pod is done |

In both, the app container **never started**:

```bash
kubectl logs bad-download -c fetch-config
kubectl logs bad-download -c app 2>&1 | head -2
```

✅ **Expected:** `ERROR: 404 Not Found`, and for `app`: an error saying the container is waiting to start (`PodInitializing`).

```bash
kubectl delete pod bad-download bad-download-x
```

---

### Lab 5: Render a config file

```bash
kubectl apply -f manifests/06-render-config.yaml
kubectl wait --for=condition=Ready pod/configured-app --timeout=60s
kubectl exec configured-app -c app -- cat /etc/app/app.conf
```

✅ **Expected:** the finished file:

```
environment = production
db_url      = postgres://shop_app:lab-only-s3cret@db.day23.svc.cluster.local:5432/shop
```

The init container filled the template from the ConfigMap with values from the Secret.

```bash
kubectl exec configured-app -c app -- env | grep -i DB_ || echo "✅ the app has no DB_* env vars"
kubectl exec configured-app -c app -- sh -c 'mount | grep /etc/app'
```

✅ **Expected:** the app has **no** secret environment variables (only the init container did), and `/etc/app` is a `tmpfs`: the rendered file with the password lives in **RAM**, never on disk.

---

### Lab 6: Init runs again (idempotency)

```bash
kubectl apply -f manifests/07-runs-again.yaml
kubectl rollout status deployment/seeder
kubectl logs deploy/seeder -c app | head -1
```

✅ **Expected:** `seed.sql now has 1 line(s)`.

Restart the Pod twice:

```bash
kubectl delete pod -l app=seeder; kubectl rollout status deployment/seeder
kubectl delete pod -l app=seeder; kubectl rollout status deployment/seeder
kubectl logs deploy/seeder -c app
```

✅ **Expected:** **3 lines**, the same `INSERT` three times. Imagine that was a real database: 3 duplicate rows. 😬 Fix ideas: write the file with `>` instead of `>>`, or use SQL that's safe to repeat (`ON CONFLICT DO NOTHING`).

Now restart only the **app** container:

```bash
kubectl exec deploy/seeder -c app -- kill 1; sleep 10
kubectl logs deploy/seeder -c app | head -1
```

✅ **Expected:** still **3 lines**. An app container restart doesn't re-run init containers; a new Pod does.

> 💡 If `kill 1` doesn't restart the container (PID 1 can ignore signals), skip this step. The rule still holds.

---

### Lab 7: Init containers and a native sidecar together

```bash
kubectl apply -f manifests/08-native-sidecar.yaml
kubectl get pod app-with-sidecar -w     # Ctrl+C when Running
```

✅ **Expected:** `Init:1/2` while `prepare` runs (the sidecar `log-shipper` already counts as started), then `Running` with **READY 2/2**: the app **and** the sidecar.

```bash
sleep 15
kubectl logs app-with-sidecar -c log-shipper --tail=6
```

✅ **Expected:**

```
[shipped] preparing...
[shipped] prepared
[shipped] order #1 processed
[shipped] order #2 processed
```

The sidecar started **first** (it caught `prepare`'s lines), kept running next to the app, and shipped everything. Compare with Broken #3, where a long-running init container without `restartPolicy: Always` blocks the Pod forever.

---

### Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace day23 day23-billing --ignore-not-found
```

---

## 10. Break and Fix

```bash
kubectl apply -f manifests/00-namespace.yaml -f manifests/04-db.yaml
```

| # | File | Symptom |
|---|---|---|
| 1 | `01-wrong-order.yaml` | `Init:Error` → `Init:CrashLoopBackOff`; the app never starts |
| 2 | `02-no-shared-volume.yaml` | Running, no errors, but nginx shows the **default** page |
| 3 | `03-stuck-init.yaml` | `Init:0/1` forever, no restarts, no error |
| 4 | `04-wait-forever.yaml` | `Init:0/1` forever; logs say `waiting for db...`, though `db` is up |

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 Wrong order.** Init containers run **in the order listed**. `compress-report` runs first and tries to read `report.txt`, which `generate-report` hasn't created yet:

```bash
kubectl logs pipeline -c compress-report     # gzip: /work/report.txt: No such file or directory
```

Swap them: `generate-report` first, then `compress-report`.

**#2 No shared volume.** The init container wrote `index.html` into **its own** filesystem, which disappears when it exits. nginx has a different filesystem (its own image). Add an `emptyDir` volume, mount it in the init container (e.g. at `/work`) **and** in nginx at `/usr/share/nginx/html`, and write the file to `/work/index.html`, like `manifests/01-first-init.yaml`.

**#3 An init container that never ends.** `metrics-agent` loops forever, so the next step (the app) never starts. If it's meant to run **alongside** the app, make it a **native sidecar**:

```yaml
  initContainers:
    - name: metrics-agent
      image: busybox:1.36
      restartPolicy: Always        # ← now it's a sidecar, and the app starts
      command: [...]
```

(Or move it to `containers:`.) Then the Pod shows `READY 2/2`.

**#4 Waiting for the wrong name.** The init container looks up `db`, but it runs in namespace `day23-billing`, so the short name means `db.day23-billing.svc.cluster.local`, which doesn't exist. The real Service is in `day23` (Day 10, Day 14). Wait for `db.day23.svc.cluster.local` instead and recreate the Pod.

**Bonus lesson:** an endless wait hides problems. Add a limit, e.g. give up after 60 tries with `exit 1`, so the Pod shows `Init:Error` instead of silently waiting forever.

</details>

Clean up: `kubectl delete namespace day23 day23-billing --ignore-not-found`

---

## 11. Commands Cheat Sheet

| Task | Command |
|---|---|
| Watch init progress | `kubectl get pod <p> -w` (`Init:1/3`, `PodInitializing`…) |
| Logs of an init container | `kubectl logs <p> -c <init-name>` |
| Init container states | `kubectl describe pod <p>` → "Init Containers:" |
| Names of init containers | `kubectl get pod <p> -o jsonpath='{.spec.initContainers[*].name}'` |
| Their exit codes | `kubectl get pod <p> -o jsonpath='{range .status.initContainerStatuses[*]}{.name}={.state.terminated.exitCode}{"\n"}{end}'` |
| Previous failed attempt | `kubectl logs <p> -c <init-name> --previous` |
| Field docs | `kubectl explain pod.spec.initContainers` |

---

## 12. Quiz and Interview Questions

### Self-check quiz

1. When do init containers run, and in what order?
2. What happens to the app containers if an init container fails?
3. What does `Init:1/3` mean? And `PodInitializing`?
4. An init container writes `/config/app.conf`. How does the app container read it?
5. Does restarting the app container re-run the init containers? Does deleting the Pod?
6. Why should init steps be idempotent?
7. What turns an init container into a native sidecar?
8. Why might you run DB migrations in a Job instead of an init container?

<details>
<summary>Answers</summary>

1. Before the app containers, one at a time, in the order listed. Each must exit 0 before the next starts.
2. They never start. The init container is retried with backoff (or the Pod fails if `restartPolicy: Never`).
3. One of three init containers has finished and the second is running. `PodInitializing`: all init containers are done and the app containers are starting.
4. Through a shared volume (e.g. `emptyDir`) mounted in both.
5. No; yes. Every new Pod start runs them again.
6. Because they can run more than once (new Pods, rescheduling); repeating them must not cause duplicates or errors.
7. `restartPolicy: Always` on the entry in `initContainers`.
8. With many replicas, every Pod would try to migrate at once. A Job runs it once, under the pipeline's control.

</details>

### 🎤 Interview questions

- What are init containers and why would you use them instead of putting the logic in the app image?
- How do init containers differ from regular containers? From sidecars?
- An application crashes on start-up because its database isn't ready yet. How would you fix it?
- How would you inject a configuration file built from secrets without exposing the secrets to the app?
- A Pod is stuck in `Init:0/1`. How do you debug it?
- What are the risks of running database migrations in init containers?
- Explain native sidecars. What problem do they solve for Jobs and for start-up ordering?

---

➡️ **Next:** Day 24: Health checks: liveness, readiness and startup probes.
