# Day 22: Jobs and CronJobs ⏱️

> Not everything should run forever. A database migration, a nightly backup, a monthly invoice run, a batch of 10,000 images to resize: these **start, do their work and finish**. Put them in a Deployment and Kubernetes restarts them forever. Today you learn **Jobs** (run to completion, with retries, parallelism and time limits) and **CronJobs** (Jobs on a schedule), plus the time-zone and overlap traps that cause real outages.

⏱️ **Time:** about 2 hours · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** intermediate

🏠 [Course home](../README.md) · ⬅️ [Day 21: DaemonSets](../module-21-daemonsets/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: tasks that should finish](#1-the-problem-tasks-that-should-finish)
2. [Jobs: run to completion](#2-jobs-run-to-completion)
3. [Anatomy of a Job](#3-anatomy-of-a-job)
4. [Many Pods: completions, parallelism, Indexed](#4-many-pods-completions-parallelism-indexed)
5. [When things fail: retries and time limits](#5-when-things-fail-retries-and-time-limits)
6. [Cleaning up finished Jobs](#6-cleaning-up-finished-jobs)
7. [CronJobs: Jobs on a schedule](#7-cronjobs-jobs-on-a-schedule)
8. [Cron syntax in 2 minutes](#8-cron-syntax-in-2-minutes)
9. [The two big CronJob traps: time zones and overlaps](#9-the-two-big-cronjob-traps-time-zones-and-overlaps)
10. [Jobs with sidecars](#10-jobs-with-sidecars)
11. [Hands-on labs](#11-hands-on-labs)
12. [Break and fix](#12-break-and-fix)
13. [Commands cheat sheet](#13-commands-cheat-sheet)
14. [Quiz and interview questions](#14-quiz-and-interview-questions)

---

## Files in This Folder

```
module-22-jobs-cronjobs/
├── README.md                          ← you are here
├── manifests/
│   ├── 00-namespace.yaml              ← namespace "day22"
│   ├── 01-deployment-vs-job.yaml      ← the same short task as a Deployment and as a Job
│   ├── 02-parallel-job.yaml           ← 6 completions, 2 at a time
│   ├── 03-indexed-job.yaml            ← each Pod gets its own index (0..3) to split work
│   ├── 04-failing-job.yaml            ← retries with Never vs OnFailure, backoffLimit
│   ├── 05-deadline-and-ttl.yaml       ← activeDeadlineSeconds + automatic cleanup
│   ├── 06-cronjob.yaml                ← every minute, in the Asia/Kolkata time zone
│   ├── 07-concurrency.yaml            ← Forbid vs Replace when runs overlap
│   └── 08-native-sidecar-job.yaml     ← a Job with a sidecar that still completes
├── broken/                            ← 4 Job/CronJob mysteries (section 12)
│   ├── 01-restart-always.yaml
│   ├── 02-bad-schedule.yaml
│   ├── 03-piling-up.yaml
│   └── 04-never-finishes.yaml
└── scripts/
    └── job-watch.sh                   ← live view: CronJobs → Jobs → Pods
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-22-jobs-cronjobs`

---

## 1. The Problem: Tasks That Should Finish

Every app has work that isn't a long-running server:

| Task | When |
|---|---|
| Database migration | Once, before a release |
| Backup of the database | Every night at 2 AM |
| Monthly invoice generation | 1st of every month |
| Resize 10,000 uploaded images | Once, as fast as possible |
| Clean up old files | Every hour |
| Train an ML model | On demand |

Try one in a Deployment (Day 9):

```
Pod starts → task finishes (exit 0) → Deployment: "a container stopped? restart it!"
→ runs again → finishes → restart → ... → CrashLoopBackOff 😵
```

A Deployment's job is to keep Pods **running forever**. You need an object whose job is to **get the work done**.

### ☕ Think of a café

| Café | Kubernetes |
|---|---|
| The barista on shift all day | **Deployment**: always running |
| "Bake 6 cakes for this order", then stop | **Job**: run until N completions |
| 2 ovens working at once | `parallelism: 2` |
| Each baker gets a numbered order slip | **Indexed** Job |
| "If a cake burns, try again, but max 3 times" | `backoffLimit: 3` |
| "If it's not done in an hour, give up" | `activeDeadlineSeconds` |
| Clear the counter 30 min after finishing | `ttlSecondsAfterFinished` |
| "Bake fresh bread every morning at 6" | **CronJob** |
| "Don't start tomorrow's bread if today's is still in the oven" | `concurrencyPolicy: Forbid` |

---

## 2. Jobs: Run to Completion

A **Job** creates Pods and keeps track of how many **succeeded** (exit code 0). When enough have, the Job is **Complete** and nothing restarts.

| | Deployment | Job |
|---|---|---|
| Goal | Keep N Pods running | Get N successful completions |
| Container exits with 0 | Restarted (it "died") | ✅ Counted as success |
| Container exits with an error | Restarted | Retried, up to `backoffLimit` |
| `restartPolicy` | `Always` only | `Never` or `OnFailure` only |
| When finished | Never finished | `Complete` or `Failed` |

```
Job ──creates──▶ Pod(s) ──exit 0──▶ COMPLETIONS 1/1 ✅ Job Complete
```

---

## 3. Anatomy of a Job

```yaml
apiVersion: batch/v1
kind: Job
metadata:
  name: report-job
spec:
  completions: 1                 # how many successful Pods are needed (default 1)
  parallelism: 1                 # how many may run at once (default 1)
  backoffLimit: 6                # retries before the Job is marked Failed (default 6)
  activeDeadlineSeconds: 600     # optional: give up after 10 minutes total
  ttlSecondsAfterFinished: 3600  # optional: delete the Job 1 hour after it finishes
  template:                      # a normal Pod template
    spec:
      restartPolicy: Never       # Never or OnFailure. Always is not allowed
      containers:
        - name: report
          image: busybox:1.36
          command: ["sh", "-c", "echo 'Total orders: 1042'"]
```

> 💡 A Job's Pods get a `job-name=<job>` label, so `kubectl logs job/report-job` and `kubectl get pods -l job-name=report-job` work.

---

## 4. Many Pods: Completions, Parallelism, Indexed

| Pattern | Settings | Use for |
|---|---|---|
| Single task | (defaults) | A migration, one report |
| Fixed number of tasks | `completions: 6`, `parallelism: 2` | 6 batches, 2 at a time |
| **Indexed** | `completionMode: Indexed` + `completions: N` | Split work into N **numbered** shards |
| Work queue | `parallelism: N`, no `completions` | Pods pull items from a queue (RabbitMQ, Redis, SQS) until it's empty |

### Indexed Jobs

Each Pod gets its number in the environment variable **`JOB_COMPLETION_INDEX`** (also in its name: `exam-results-2-xxxxx`):

```
Pod 0 → students A-F
Pod 1 → students G-L
Pod 2 → students M-R
Pod 3 → students S-Z
```

If Pod 2 fails, **only index 2** is retried. Great for splitting a big dataset without a queue.

---

## 5. When Things Fail: Retries and Time Limits

### restartPolicy: Never vs OnFailure

| | `Never` | `OnFailure` |
|---|---|---|
| On failure | A **new Pod** is created | The **same Pod** restarts its container |
| You see | Several Pods with `Error` | One Pod with `RESTARTS 3` |
| Logs of earlier attempts | ✅ Kept in the old Pods | Only the previous attempt (`kubectl logs --previous`) |
| Good for | Debugging, clean retries | Saving resources, keeping local files between tries |

### backoffLimit

Retries happen with growing delays (about 10s, 20s, 40s…, capped at 6 minutes). After `backoffLimit` failures:

```
Job status:  Failed    reason: BackoffLimitExceeded
```

### activeDeadlineSeconds

A **total** time limit for the whole Job, including retries. When reached, running Pods are killed:

```
Job status:  Failed    reason: DeadlineExceeded
```

Use it for anything that could hang: a stuck network call shouldn't block your nightly pipeline forever.

> 💡 For finer control, a **`podFailurePolicy`** can say "exit code 42 means a bug: fail the Job immediately, don't retry" or "Pod evicted by node maintenance: don't count it as a failure".

---

## 6. Cleaning Up Finished Jobs

Finished Jobs and their Pods **stay around** by default (so you can read logs). Thousands of them clutter the cluster.

| Way | How |
|---|---|
| `ttlSecondsAfterFinished: 3600` | The Job **and its Pods** delete themselves 1 hour after finishing ✅ |
| CronJob history limits | `successfulJobsHistoryLimit` (default 3) and `failedJobsHistoryLimit` (default 1) |
| By hand | `kubectl delete job <name>` (deletes its Pods too) |

> ⚠️ Once a Job is gone, its logs are gone too. Ship logs to a central system (Day 21's log collector!) before cleanup.

---

## 7. CronJobs: Jobs on a Schedule

A **CronJob** creates a **Job** at each scheduled time:

```
CronJob "sales-report" (every minute)
 ├── Job sales-report-29012341 ── Pod ✅
 ├── Job sales-report-29012342 ── Pod ✅
 └── Job sales-report-29012343 ── Pod 🏃 running
```

```yaml
apiVersion: batch/v1
kind: CronJob
metadata:
  name: sales-report
spec:
  schedule: "0 2 * * *"              # every day at 02:00
  timeZone: "Asia/Kolkata"           # IST. Without it: the controller's zone (usually UTC)
  concurrencyPolicy: Forbid          # what if the previous run is still going?
  startingDeadlineSeconds: 300       # if a run was missed (cluster down), still start it within 5 min
  successfulJobsHistoryLimit: 3
  failedJobsHistoryLimit: 1
  suspend: false                     # true = pause the schedule
  jobTemplate:                       # a full Job spec
    spec:
      template:
        spec:
          restartPolicy: OnFailure
          containers:
            - name: report
              image: busybox:1.36
              command: ["sh", "-c", "echo report"]
```

Run a CronJob **right now**, without waiting (great for testing):

```bash
kubectl create job manual-run-1 --from=cronjob/sales-report
```

---

## 8. Cron Syntax in 2 Minutes

```
┌───────────── minute        (0-59)
│ ┌─────────── hour          (0-23)
│ │ ┌───────── day of month  (1-31)
│ │ │ ┌─────── month         (1-12)
│ │ │ │ ┌───── day of week   (0-6, Sunday = 0; or SUN-SAT)
│ │ │ │ │
* * * * *
```

| Schedule | Means |
|---|---|
| `*/5 * * * *` | Every 5 minutes |
| `0 * * * *` | Every hour, on the hour |
| `0 2 * * *` | Every day at 02:00 |
| `30 9 * * 1-5` | 09:30, Monday to Friday |
| `0 0 1 * *` | Midnight on the 1st of every month |
| `0 18 * * 0` | Sundays at 18:00 |
| `@daily` / `@hourly` / `@weekly` | Shortcuts |

> 💡 Exactly **5 fields** ([Broken #2](#12-break-and-fix)). Tools like crontab.guru explain any expression in plain English.

---

## 9. The Two Big CronJob Traps: Time Zones and Overlaps

### 🕑 Trap 1: time zones

Without `timeZone`, the schedule uses the **kube-controller-manager's** time zone, which is **UTC** on almost every cluster.

```
schedule: "0 9 * * *"   # you meant 9 AM in India...
→ runs at 09:00 UTC = 2:30 PM IST 😬
```

Always set `timeZone: "Asia/Kolkata"` (or your zone, an IANA name). Daylight-saving zones also skip or repeat runs on change days; schedule critical jobs outside those hours.

### 🔁 Trap 2: overlapping runs

What if a run is still going when the next one is due?

| `concurrencyPolicy` | Behaviour | Use for |
|---|---|---|
| **Allow** (default) | Start another one anyway: runs **pile up** | Independent, short tasks |
| **Forbid** | **Skip** the new run while one is active | Backups, anything that must not run twice |
| **Replace** | **Kill** the running one, start the new one | "Only the latest matters" (e.g. refreshing a cache) |

> 😱 With `Allow`, a slow backup scheduled every hour can end up with 5 copies writing to the same database at once ([Broken #3](#12-break-and-fix)).

### Also good to know

- CronJobs are **at least once, best effort**: in rare cases a run can be **missed** or happen **twice**. Make jobs **idempotent** (safe to run twice: e.g. "create the report if it doesn't exist").
- If too many runs are missed (cluster down a long time), the controller may skip them. `startingDeadlineSeconds` controls how late a missed run may still start.

---

## 10. Jobs with Sidecars

A Job is complete when **all** its regular containers exit. Add a "helper" container that never exits (log shipper, proxy), and the Job **never finishes** ([Broken #4](#12-break-and-fix)).

The modern fix is a **native sidecar**: declare it as an **init container with `restartPolicy: Always`**:

```yaml
initContainers:
  - name: log-shipper
    image: busybox:1.36
    restartPolicy: Always        # ← runs alongside the main container
    command: ["sh", "-c", "while true; do echo shipping...; sleep 5; done"]
containers:
  - name: upload                 # when this finishes, the sidecar is stopped automatically
    image: busybox:1.36
    command: ["sh", "-c", "echo uploading; sleep 10"]
```

Native sidecars start **before** the main container and are stopped **after** it finishes, so the Job completes. They're built into recent Kubernetes versions (any current kind cluster).

---

## 11. Hands-on Labs

### Before you start

```bash
kubectl apply -f manifests/00-namespace.yaml
kubectl config set-context --current --namespace=day22   # so you can skip -n day22
```

> 💡 Keep `bash scripts/job-watch.sh` running in a second terminal.

---

### Lab 1: Deployment vs Job

```bash
kubectl apply -f manifests/01-deployment-vs-job.yaml
sleep 40
kubectl get pods
```

✅ **Expected:**

```
NAME                             READY   STATUS             RESTARTS
report-deploy-6d8f...            0/1     CrashLoopBackOff   3          ← keeps "dying" and restarting
report-job-x2k9p                 0/1     Completed          0          ← done ✅
```

```bash
kubectl get job report-job
kubectl logs job/report-job
```

✅ **Expected:** `COMPLETIONS 1/1`, and the log `Total orders: 1042. Done!`. The same task, two very different outcomes.

```bash
kubectl delete deployment report-deploy
```

---

### Lab 2: Inspect a Job

```bash
kubectl describe job report-job | grep -E "Parallelism|Completions|Pods Statuses|Completed"
kubectl get job report-job -o jsonpath='{.status.conditions[*].type}{"\n"}'
kubectl get pods -l job-name=report-job --show-labels
```

✅ **Expected:** `Pods Statuses: 0 Active / 1 Succeeded / 0 Failed`, conditions including `Complete`, and Pods labelled `job-name=report-job`.

Wait for a Job in a script (CI pipelines do this):

```bash
kubectl wait --for=condition=complete job/report-job --timeout=60s && echo "✅ ready for the next step"
```

---

### Lab 3: 6 completions, 2 at a time

```bash
kubectl apply -f manifests/02-parallel-job.yaml
kubectl get pods -l job-name=resize-images -w      # Ctrl+C after ~30s
```

✅ **Expected:** Pods appear **2 at a time**; as each pair finishes, the next pair starts. After about 25 seconds: `COMPLETIONS 6/6`.

```bash
kubectl logs -l job-name=resize-images --prefix
```

---

### Lab 4: An Indexed Job

```bash
kubectl apply -f manifests/03-indexed-job.yaml
kubectl wait --for=condition=complete job/exam-results --timeout=90s
kubectl logs -l job-name=exam-results --prefix | grep publishing | sort
```

✅ **Expected:** each Pod handled a different part:

```
Pod index 0 publishing results for students A-F
Pod index 1 publishing results for students G-L
Pod index 2 publishing results for students M-R
Pod index 3 publishing results for students S-Z
```

```bash
kubectl get pods -l job-name=exam-results -L batch.kubernetes.io/job-completion-index
```

---

### Lab 5: Failures, retries and backoffLimit

```bash
kubectl apply -f manifests/04-failing-job.yaml
sleep 120
kubectl get pods -l 'job-name in (fail-never,fail-onfailure)'
kubectl get jobs fail-never fail-onfailure
```

✅ **Expected:**

- `fail-never`: **4 Pods**, all `Error` (1 try + 3 retries, each a **new** Pod)
- `fail-onfailure`: **1 Pod** with several `RESTARTS` (the same Pod retried)
- both Jobs end up **Failed**, after growing delays between tries

```bash
kubectl describe job fail-never | grep -A3 Conditions
kubectl logs $(kubectl get pods -l job-name=fail-never -o jsonpath='{.items[0].metadata.name}')
```

✅ **Expected:** reason `BackoffLimitExceeded`; the log shows `ERROR: connection refused`. With `Never`, every failed attempt's logs are kept, which is handy for debugging.

---

### Lab 6: A time limit

```bash
kubectl apply -f manifests/05-deadline-and-ttl.yaml
sleep 20
kubectl get job slow-export
kubectl describe job slow-export | grep -A3 Conditions
```

✅ **Expected:** `Failed` with reason **`DeadlineExceeded`**. The export would take 120s; the Job was allowed 15s.

---

### Lab 7: Self-cleaning Jobs

`quick-task` (applied in Lab 6) has `ttlSecondsAfterFinished: 30`:

```bash
kubectl get job quick-task
sleep 40
kubectl get job quick-task
```

✅ **Expected:** first `Complete`, then `NotFound`. The Job and its Pod deleted themselves.

---

### Lab 8: Your first CronJob

```bash
kubectl apply -f manifests/06-cronjob.yaml
kubectl get cronjob sales-report
```

Wait 2–3 minutes (watch `job-watch.sh`), then:

```bash
kubectl get jobs
kubectl logs -l job-name --prefix --tail=1 | grep "Sales report"
```

✅ **Expected:** a new Job named `sales-report-<number>` every minute, each printing `[HH:MM:SS] Sales report: ...` in **Indian time**. After 4+ runs, only the **last 3** successful Jobs remain (`successfulJobsHistoryLimit: 3`).

Don't want to wait? Trigger a run now:

```bash
kubectl create job report-now --from=cronjob/sales-report
kubectl logs job/report-now
```

Pause and resume the schedule:

```bash
kubectl patch cronjob sales-report -p '{"spec":{"suspend":true}}'
kubectl get cronjob sales-report          # SUSPEND True: no new Jobs
kubectl patch cronjob sales-report -p '{"spec":{"suspend":false}}'
```

---

### Lab 9: Overlapping runs: Forbid vs Replace

Each "backup" takes 150s, but the schedule is every minute:

```bash
kubectl apply -f manifests/07-concurrency.yaml
sleep 200
kubectl get jobs -o custom-columns=JOB:.metadata.name,ACTIVE:.status.active,SUCCEEDED:.status.succeeded,FAILED:.status.failed | grep backup
kubectl get pods | grep backup
```

✅ **Expected:**

- `backup-forbid`: **only one** Job at a time. Runs that came due while it was busy were **skipped**
- `backup-replace`: a new Job every minute, and the **previous one is killed** each time, so none ever finishes 😅 (Replace is wrong for long backups)

```bash
kubectl describe cronjob backup-forbid | grep -i -A5 Events
kubectl delete cronjob backup-forbid backup-replace
```

---

### Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace day22
```

---

## 12. Break and Fix

```bash
kubectl apply -f manifests/00-namespace.yaml
```

| # | File | Symptom |
|---|---|---|
| 1 | `01-restart-always.yaml` | `kubectl apply` fails |
| 2 | `02-bad-schedule.yaml` | `kubectl apply` fails |
| 3 | `03-piling-up.yaml` | After a few minutes, 3–5 backup Pods run **at the same time** |
| 4 | `04-never-finishes.yaml` | The upload finished, but the Job stays `0/1` and the Pod stays Running forever |

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 restartPolicy: Always.** Error: `Unsupported value: "Always": supported values: "OnFailure", "Never"`. A Job's Pods must be allowed to **finish**. Use `Never` or `OnFailure`.

**#2 Only 4 fields.** `*/5 * * *` is missing one field. The API rejects the unparseable schedule. Every 5 minutes is `*/5 * * * *` (5 fields).

**#3 Runs piling up.** `concurrencyPolicy` defaults to **Allow**: every minute a new 3-minute backup starts, on top of the ones still running. Fix:

```yaml
spec:
  concurrencyPolicy: Forbid
```

And give long jobs an `activeDeadlineSeconds`, so a stuck run can't block all future runs forever. (And put the schedule back to nightly! 😄)

**#4 A helper container that never exits.** A Job's Pod finishes only when **all regular containers** exit. `log-shipper` loops forever, so the Pod and the Job never complete:

```bash
kubectl logs job/upload-invoices -c upload        # "Upload complete" was printed long ago
kubectl get pod -l job-name=upload-invoices       # 1/2 READY, still Running
```

Fix: make the helper a **native sidecar** (an init container with `restartPolicy: Always`), as in `manifests/08-native-sidecar-job.yaml`. Apply that file and watch it reach `Complete` about 10 seconds after starting.

</details>

Clean up: `kubectl delete namespace day22`

---

## 13. Commands Cheat Sheet

| Task | Command |
|---|---|
| Quick Job | `kubectl create job hello --image=busybox:1.36 -- echo hello` |
| Quick CronJob | `kubectl create cronjob tick --image=busybox:1.36 --schedule="*/1 * * * *" -- date` |
| List | `kubectl get jobs` · `kubectl get cronjobs` (short: `cj`) |
| Logs of a Job | `kubectl logs job/<name>` |
| A Job's Pods | `kubectl get pods -l job-name=<name>` |
| Wait for completion | `kubectl wait --for=condition=complete job/<name> --timeout=300s` |
| Why did it fail? | `kubectl describe job <name>` → Conditions, Events |
| Run a CronJob now | `kubectl create job <name> --from=cronjob/<cronjob>` |
| Pause / resume | `kubectl patch cronjob <name> -p '{"spec":{"suspend":true}}'` (or `false`) |
| Delete a Job and its Pods | `kubectl delete job <name>` |
| Field docs | `kubectl explain job.spec` · `kubectl explain cronjob.spec` |

---

## 14. Quiz and Interview Questions

### Self-check quiz

1. What happens if you run a task that exits with code 0 in a Deployment? In a Job?
2. Which `restartPolicy` values can a Job use?
3. A Job has `completions: 6` and `parallelism: 2`. How does it run?
4. What's the difference between `restartPolicy: Never` and `OnFailure` when a Job's Pod fails?
5. What do `backoffLimit` and `activeDeadlineSeconds` do?
6. A CronJob has `schedule: "0 9 * * *"` and no `timeZone`. When does it run, in IST?
7. A backup takes 3 hours and runs every hour. Which `concurrencyPolicy` should you use?
8. A Job's main container finished, but the Job never completes. What's a likely cause?

<details>
<summary>Answers</summary>

1. Deployment: it's restarted again and again (CrashLoopBackOff). Job: it's counted as a success, and the Job completes.
2. `Never` or `OnFailure`.
3. Two Pods at a time, until 6 have succeeded.
4. `Never` creates a new Pod for each retry; `OnFailure` restarts the container in the same Pod.
5. `backoffLimit`: how many retries before the Job is marked Failed. `activeDeadlineSeconds`: a total time limit for the whole Job.
6. Usually 09:00 UTC = 14:30 IST, because the controller normally runs in UTC. Set `timeZone: "Asia/Kolkata"`.
7. `Forbid`, so runs never overlap (plus a deadline for stuck runs).
8. Another container in the Pod (a helper or sidecar) never exits. Make it a native sidecar.

</details>

### 🎤 Interview questions

- When would you use a Job instead of a Deployment? Give real examples.
- How would you run a database migration as part of a release pipeline?
- Explain `completions`, `parallelism` and Indexed Jobs. How would you process 1 million records in parallel?
- How do retries work in a Job? How do you stop a buggy Job from retrying forever?
- What are the common mistakes with CronJobs in production?
- A nightly CronJob didn't run last night. How do you investigate?
- How do you handle sidecars (like a proxy or log shipper) in Jobs?

---

➡️ **Next:** Day 23: Health checks: liveness, readiness and startup probes.
