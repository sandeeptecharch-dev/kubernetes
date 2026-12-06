# Day 24: Health Probes 🩺

> `STATUS: Running` only means the **process** is alive. It doesn't mean your app **works**. A deadlocked app, an app returning errors, an app still loading its data: all "Running". **Probes** let Kubernetes ask your app three questions: *Have you finished starting?* (**startup**) *Are you stuck?* (**liveness**) *Can you take traffic right now?* (**readiness**). Get them right and Kubernetes heals your app; get them wrong and it can take your whole site down. Today you'll see both.

⏱️ **Time:** about 2 hours · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** intermediate

🏠 [Course home](../README.md) · ⬅️ [Day 23: Init Containers](../module-23-init-containers/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: Running ≠ working](#1-the-problem-running--working)
2. [Three probes, three questions](#2-three-probes-three-questions)
3. [How a probe checks: httpGet, tcpSocket, exec, grpc](#3-how-a-probe-checks-httpget-tcpsocket-exec-grpc)
4. [The timing knobs](#4-the-timing-knobs)
5. [Liveness: restart when stuck](#5-liveness-restart-when-stuck)
6. [Readiness: traffic only when ready](#6-readiness-traffic-only-when-ready)
7. [Startup: protect slow starters](#7-startup-protect-slow-starters)
8. [The golden rules (and the cascading-failure trap)](#8-the-golden-rules-and-the-cascading-failure-trap)
9. [Hands-on labs](#9-hands-on-labs)
10. [Break and fix](#10-break-and-fix)
11. [Probe debugging checklist](#11-probe-debugging-checklist)
12. [Commands cheat sheet](#12-commands-cheat-sheet)
13. [Quiz and interview questions](#13-quiz-and-interview-questions)

---

## Files in This Folder

```
module-24-health-probes/
├── README.md                       ← you are here
├── manifests/
│   ├── 00-namespace.yaml           ← namespace "day24"
│   ├── 01-no-probes.yaml           ← a breakable web app with NO probes + Service
│   ├── 02-liveness.yaml            ← liveness on /livez: restart when it fails
│   ├── 03-readiness.yaml           ← readiness on /readyz: 3 replicas behind a Service
│   ├── 04-slow-start.yaml          ← 30s boot: liveness only vs startup probe
│   ├── 05-exec-and-tcp.yaml        ← exec and tcpSocket probes
│   ├── 06-dependency-trap.yaml     ← DB check in liveness (bad) vs readiness (good)
│   └── 07-client.yaml              ← client Pod for traffic
├── broken/                         ← 4 probe mistakes (section 10)
│   ├── 01-wrong-port.yaml
│   ├── 02-timeout.yaml
│   ├── 03-success-threshold.yaml
│   └── 04-ready-never.yaml
└── scripts/
    ├── probe-watch.sh              ← live view: READY, RESTARTS, endpoints, probe events
    └── traffic.sh                  ← 20 requests to a Service, answers counted
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-24-health-probes`

### The demo app

Every app today is a tiny busybox web server on port 8080 serving three **files**: `/index.html`, `/livez` and `/readyz`. Delete a file and that URL returns **404**, so you can break and fix health on demand:

```bash
kubectl exec <pod> -- rm /www/livez        # liveness now fails
kubectl exec <pod> -- rm /www/readyz       # readiness now fails
kubectl exec <pod> -- sh -c 'echo ok > /www/readyz'   # readiness passes again
```

---

## 1. The Problem: Running ≠ Working

Kubernetes already restarts a container whose **process exits** (Day 6). But many failures don't exit:

| Failure | Process alive? | What users see |
|---|---|---|
| Deadlock: all threads stuck | ✅ Yes | Timeouts |
| Out of database connections | ✅ Yes | 500 errors |
| Still loading 2 GB of data at start-up | ✅ Yes | Errors or empty pages |
| Lost connection to a dependency | ✅ Yes | Errors for some requests |
| Overloaded, temporarily | ✅ Yes | Slow or failed requests |

In all of these, `kubectl get pods` says **Running** and the Service keeps sending traffic. 😱 ([Lab 1](#lab-1-running-but-broken))

### 🏥 Think of a hospital

| Hospital | Kubernetes |
|---|---|
| "Is the patient breathing?" Not breathing → resuscitate | **Liveness**: failing → **restart** the container |
| "Can this doctor see patients now?" In surgery → don't send patients, but don't fire the doctor! | **Readiness**: failing → **no traffic**, no restart |
| "A new surgeon is still scrubbing in. Don't check them yet." | **Startup**: protect slow starters |
| The nurse doing rounds every few minutes | The **kubelet**, probing on a timer |
| "3 missed checks in a row before raising the alarm" | `failureThreshold: 3` |

---

## 2. Three Probes, Three Questions

| Probe | Question | On failure | Runs |
|---|---|---|---|
| **startupProbe** | "Have you finished starting?" | Container restarted (if it never succeeds within its budget) | First. **Liveness and readiness wait** until it succeeds once |
| **livenessProbe** | "Are you alive, or stuck?" | **Container restarted** | The whole life of the container |
| **readinessProbe** | "Can you serve traffic right now?" | **Removed from Service endpoints**. Not restarted | The whole life of the container |

```
container starts
     │
     ▼
startupProbe ──(succeeds once)──▶ livenessProbe + readinessProbe (run in parallel, forever)
     │                                 │                 │
 never succeeds                 fails N times      fails / passes
     ▼                                 ▼                 ▼
  restart                          restart        out of / back into the Service
```

All three are optional. With no probes at all, Kubernetes treats a running container as alive **and** ready.

> 💡 Probes are run by the **kubelet** on the Pod's node, not by the Service or the API server.

---

## 3. How a Probe Checks: httpGet, tcpSocket, exec, grpc

| Type | Healthy when | Good for |
|---|---|---|
| `httpGet` | HTTP status **200–399** | Web apps and APIs (most common) |
| `tcpSocket` | A TCP connection opens | Databases, caches, non-HTTP servers |
| `exec` | The command exits with **0** | Anything you can check with a script |
| `grpc` | The gRPC health service says `SERVING` | gRPC services |

```yaml
livenessProbe:
  httpGet:
    path: /livez
    port: http            # a named container port, or a number
    # httpHeaders: [{ name: X-Probe, value: kubelet }]
readinessProbe:
  tcpSocket:
    port: 5432
startupProbe:
  exec:
    command: ["cat", "/tmp/ready"]
```

> ⚠️ `exec` probes start a process inside your container on every check. Keep them light, and remember they're limited by `timeoutSeconds` too ([Broken #2](#10-break-and-fix)).

---

## 4. The Timing Knobs

| Field | Default | Meaning |
|---|---|---|
| `initialDelaySeconds` | 0 | Wait this long after the container starts before the first check |
| `periodSeconds` | 10 | Check every N seconds |
| `timeoutSeconds` | **1** | Each check must answer within N seconds, or it counts as a failure |
| `failureThreshold` | 3 | This many failures **in a row** = failed |
| `successThreshold` | 1 | This many successes in a row = healthy again. **Must be 1** for liveness and startup ([Broken #3](#10-break-and-fix)) |

The two numbers to calculate:

```
Time until action  ≈  failureThreshold × periodSeconds
   liveness 3 × 5s  =  restart after ~15s of failing

Startup budget     =  failureThreshold × periodSeconds
   startup 12 × 5s  =  up to 60s to boot
```

> 💡 The 1-second default `timeoutSeconds` catches many teams out: a health endpoint that's a bit slow under load fails its probe, and a busy app gets restarted at the worst moment.

---

## 5. Liveness: Restart When Stuck

Use liveness to recover from states the app **can't get out of by itself**: deadlocks, a stuck event loop, a corrupted internal state.

```
/livez → 200 ✅ → 200 ✅ → 404 ❌ → 404 ❌ → 404 ❌ → kubelet: "Liveness probe failed" → restart
```

What you see afterwards ([Lab 2](#lab-2-liveness-restarts-a-stuck-container)):

```
RESTARTS: 1
Events:  Warning  Unhealthy  Liveness probe failed: HTTP probe failed with statuscode: 404
         Normal   Killing    Container web failed liveness probe, will be restarted
```

A liveness endpoint should check **only the app itself**: "is my process responsive?". Not the database, not other services (section 8).

---

## 6. Readiness: Traffic Only When Ready

Readiness controls the Pod's **Ready** condition:

| Readiness | Pod `READY` | In the Service's EndpointSlice | Restarted? |
|---|---|---|---|
| Passing | `1/1` | ✅ ready: gets traffic | No |
| Failing | `0/1` | ❌ not ready: no traffic | **No** |

You've already relied on it:

- **Day 9:** a rolling update waits for new Pods to be **ready** before removing old ones
- **Day 10:** a Service only sends traffic to **ready** Pods

Use readiness for **temporary** "don't send me traffic" situations: still warming up, overloaded, a dependency unavailable, shutting down. The Pod comes back automatically when it passes again ([Lab 3](#lab-3-readiness-takes-a-pod-out-of-traffic)).

---

## 7. Startup: Protect Slow Starters

An app that needs 30–120 seconds to start (big JVM apps, apps loading large models or caches) has a problem with liveness:

```
liveness: every 5s, 3 failures
t=5s  ❌  t=10s ❌  t=15s ❌ → restart → boot again from zero → ❌ ❌ ❌ → restart → ... forever 😵
```

The old fix was a big `initialDelaySeconds`, but that also delays detecting real problems on every start. The modern fix is a **startup probe**:

```yaml
startupProbe:                     # gate during boot
  httpGet: { path: /livez, port: http }
  periodSeconds: 5
  failureThreshold: 12            # up to 60s to start
livenessProbe:                    # after start-up: fast and strict
  httpGet: { path: /livez, port: http }
  periodSeconds: 5
  failureThreshold: 3
```

While the startup probe hasn't succeeded, liveness and readiness are **paused**. Once it succeeds, it never runs again for that container ([Lab 4](#lab-4-slow-start-the-startup-probe)).

---

## 8. The Golden Rules (and the Cascading-Failure Trap)

### 💥 The trap: checking dependencies in liveness

```
livenessProbe: "can I reach the database?"

Database goes down for 1 minute
→ liveness fails in ALL 30 Pods
→ Kubernetes restarts ALL 30 Pods
→ restarts don't fix the database, so they fail again → CrashLoopBackOff everywhere
→ database comes back, but your app is now in long restart backoffs
→ a 1-minute DB blip became a 10-minute total outage 😱
```

You'll cause this on purpose in [Lab 6](#lab-6-the-cascading-failure-trap).

### ✅ The rules

| # | Rule |
|---|---|
| 1 | **Liveness checks only the process itself.** Never databases or other services. A restart must be able to fix what liveness detects |
| 2 | **Readiness may consider dependencies**, carefully. A dependency that's down for everyone makes **all** Pods unready; sometimes it's better to stay ready and return clear errors. Decide on purpose |
| 3 | **Use separate endpoints**: `/livez` (cheap: "I'm running") and `/readyz` (can I serve?). Many frameworks provide them (Spring Boot Actuator has liveness and readiness groups) |
| 4 | **Use a startup probe** for slow starters instead of a huge `initialDelaySeconds` |
| 5 | **Keep probes cheap and fast**: no heavy queries, no calls fanning out to other services |
| 6 | **Set `timeoutSeconds` realistically**: the 1s default is often too tight under load |
| 7 | **Be gentle with liveness**: a liveness probe that's too strict causes more outages than it prevents. Readiness everywhere; liveness only when it helps |

---

## 9. Hands-on Labs

### Before you start

```bash
kubectl apply -f manifests/00-namespace.yaml -f manifests/07-client.yaml
kubectl config set-context --current --namespace=day24   # so you can skip -n day24
```

> 💡 Keep `bash scripts/probe-watch.sh <app>` running in a second terminal for each lab.

---

### Lab 1: Running, but broken

```bash
kubectl apply -f manifests/01-no-probes.yaml
kubectl rollout status deployment/shop-noprobe
bash scripts/traffic.sh shop-noprobe
```

✅ **Expected:** 20 answers, roughly half from each Pod.

Break one Pod's app (its home page disappears):

```bash
POD=$(kubectl get pods -l app=shop-noprobe -o jsonpath='{.items[0].metadata.name}')
kubectl exec $POD -- rm /www/index.html
kubectl get pods -l app=shop-noprobe
bash scripts/traffic.sh shop-noprobe
```

✅ **Expected:** both Pods `Running`, `1/1` READY, no restarts. But about **half** the requests now fail. Kubernetes has no idea anything is wrong. That's what probes fix.

---

### Lab 2: Liveness restarts a stuck container

```bash
kubectl apply -f manifests/02-liveness.yaml
kubectl rollout status deployment/shop-live
bash scripts/probe-watch.sh shop-live      # second terminal
```

"Get the app stuck":

```bash
kubectl exec deploy/shop-live -- rm /www/livez
```

✅ **Expected:** after ~15 seconds (3 failures × 5s), `RESTARTS` goes to **1**. The events show:

```
Liveness probe failed: HTTP probe failed with statuscode: 404
Container web failed liveness probe, will be restarted
```

```bash
kubectl exec deploy/shop-live -- ls /www
```

✅ **Expected:** `livez` is back: the container restarted fresh and recreated it. **Self-healing.** Same Pod name, same IP; only the container was restarted.

---

### Lab 3: Readiness takes a Pod out of traffic

```bash
kubectl apply -f manifests/03-readiness.yaml
kubectl rollout status deployment/shop-ready
bash scripts/probe-watch.sh shop-ready     # second terminal
bash scripts/traffic.sh shop-ready
```

✅ **Expected:** traffic spread over 3 Pods; 3 ready endpoints.

Make one Pod "not ready":

```bash
POD=$(kubectl get pods -l app=shop-ready -o jsonpath='{.items[0].metadata.name}')
kubectl exec $POD -- rm /www/readyz
sleep 5
kubectl get pods -l app=shop-ready
bash scripts/traffic.sh shop-ready
```

✅ **Expected:** that Pod is `0/1` READY, `RESTARTS 0`, marked `ready=false` in the endpoints, and it gets **no traffic**: all 20 answers come from the other 2 Pods. **No errors for users.**

Bring it back:

```bash
kubectl exec $POD -- sh -c 'echo ok > /www/readyz'
sleep 4; bash scripts/traffic.sh shop-ready
```

✅ **Expected:** back to `1/1` and receiving traffic again, still with 0 restarts.

---

### Lab 4: Slow start: the startup probe

```bash
kubectl apply -f manifests/04-slow-start.yaml
kubectl get pods -l 'app in (slow-liveness-only,slow-with-startup)' -w    # watch ~2 minutes, then Ctrl+C
```

✅ **Expected:**

| Deployment | What happens |
|---|---|
| `slow-liveness-only` | Restarted after ~15s, **every time**, before it ever finishes its 30s boot → `CrashLoopBackOff`. It never serves a single request |
| `slow-with-startup` | `0/1` for ~30s while booting (no restarts), then `1/1` Running |

```bash
kubectl describe pod -l app=slow-liveness-only | grep -E "Liveness|Killing" | tail -3
kubectl logs deploy/slow-with-startup
```

The difference is one block of YAML: `startupProbe` with a 60-second budget.

```bash
kubectl delete deployment slow-liveness-only
```

---

### Lab 5: exec and tcpSocket probes

```bash
kubectl apply -f manifests/05-exec-and-tcp.yaml
kubectl wait --for=condition=Ready pod/worker-exec pod/cache-tcp --timeout=60s
kubectl exec worker-exec -- rm /tmp/healthy
sleep 15
kubectl get pod worker-exec
kubectl describe pod cache-tcp | grep -A1 Readiness
```

✅ **Expected:** `worker-exec` has `RESTARTS 1` (`cat /tmp/healthy` failed twice → restart, and the restart recreated the file). `cache-tcp` shows a `tcp-socket :8080` readiness probe and is Ready.

---

### Lab 6: The cascading-failure trap

```bash
kubectl apply -f manifests/06-dependency-trap.yaml
kubectl rollout status deployment/shop-bad
kubectl rollout status deployment/shop-good
kubectl get pods -l 'app in (shop-bad,shop-good)'
```

✅ **Expected:** 6 Pods, all `1/1`, 0 restarts.

Now the database "goes down":

```bash
kubectl delete service db
sleep 60
kubectl get pods -l 'app in (shop-bad,shop-good)'
```

✅ **Expected:**

| App | Probe checking the DB | Result |
|---|---|---|
| `shop-bad` | liveness | **All 3 restarting**, restart counts climbing, heading for CrashLoopBackOff 💥 |
| `shop-good` | readiness | All 3 `0/1` (no traffic), **0 restarts** 😌 |

Bring the database back:

```bash
kubectl apply -f manifests/06-dependency-trap.yaml
sleep 30
kubectl get pods -l 'app in (shop-bad,shop-good)'
```

✅ **Expected:** `shop-good` is `1/1` again within seconds, with no restarts. `shop-bad` may still be stuck in a **backoff** wait before its next restart attempt. **A restart can't fix a database.** That's why liveness must never check dependencies.

> 💡 DNS answers can be cached for up to ~30 seconds (Day 14), so allow a little extra time for each change.

---

### Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace day24
```

---

## 10. Break and Fix

```bash
kubectl apply -f manifests/00-namespace.yaml -f manifests/07-client.yaml
```

| # | File | Symptom |
|---|---|---|
| 1 | `01-wrong-port.yaml` | Works for a few seconds, then restarts; RESTARTS climbing; app logs look fine |
| 2 | `02-timeout.yaml` | The check works by hand, but the container restarts every ~15s |
| 3 | `03-success-threshold.yaml` | `kubectl apply` fails |
| 4 | `04-ready-never.yaml` | Running, `0/1` READY forever, no restarts; the Service never answers |

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 Wrong port.** The app listens on **8080**; the liveness probe checks port **80**. Nothing answers, so after 2 failures the container is restarted, over and over:

```bash
kubectl describe pod catalog | grep -A2 Liveness   # connect: connection refused ... :80
```

Fix: `port: 8080` (or name the port `http` and use `port: http`, which keeps probe and container in sync).

**#2 Timeout too short.** The check takes ~2 seconds, but `timeoutSeconds` defaults to **1**. Every check times out, so after 3 failures (~15s) the container is restarted:

```bash
kubectl describe pod reports | grep -i "timed out\|Liveness"
```

Fix: make the check faster, or set `timeoutSeconds: 5`. Health checks should be quick; a 2-second check is a warning sign in itself.

**#3 successThreshold on liveness.** Error: `successThreshold: must be 1`. For liveness and startup probes one success is always enough. Only **readiness** may use a higher `successThreshold`. Remove it, or move the rule to the readiness probe.

**#4 Readiness checks a path that doesn't exist.** The probe checks `/health`; the app serves `/readyz`. Every check gets a 404, so the Pods are never Ready, never get traffic, and are never restarted (readiness doesn't restart):

```bash
kubectl describe pod -l app=cart | grep Readiness
kubectl get endpointslices -l kubernetes.io/service-name=cart    # endpoints, all not ready
```

Fix the path to `/readyz`. A classic after renaming endpoints or switching frameworks.

</details>

Clean up: `kubectl delete namespace day24`

---

## 11. Probe Debugging Checklist

| Symptom | Likely cause | Check |
|---|---|---|
| RESTARTS climbing, app logs fine | Liveness failing: wrong port/path, timeout too short, threshold too strict | `kubectl describe pod` → Events: `Liveness probe failed: ...` |
| Restarts only during start-up | No startup probe for a slow app | Boot time vs `failureThreshold × periodSeconds` |
| Running but `0/1` forever | Readiness failing: wrong path, a dependency down | `kubectl describe pod` → `Readiness probe failed: ...` |
| Service has no ready endpoints | All Pods not ready | `kubectl get endpointslices -l kubernetes.io/service-name=<svc>` |
| All Pods restart together | Liveness checks a shared dependency | Move that check to readiness (or drop it) |
| Rollout stuck | New Pods never ready (Day 9) | `kubectl rollout status`, readiness events |
| Probe passes by hand but fails for kubelet | Timeout, wrong port, app listening on `127.0.0.1` only (Day 13) | `kubectl exec <pod> -- netstat -tln`, `timeoutSeconds` |

---

## 12. Commands Cheat Sheet

| Task | Command |
|---|---|
| Ready and restart counts | `kubectl get pods` (READY, RESTARTS) |
| Probe config and recent failures | `kubectl describe pod <p>` → Liveness / Readiness / Startup lines + Events |
| Only probe events | `kubectl get events --field-selector reason=Unhealthy` |
| Why did it restart? | `kubectl describe pod <p> \| grep -A5 "Last State"` |
| Logs before the restart | `kubectl logs <p> --previous` |
| Ready endpoints of a Service | `kubectl get endpointslices -l kubernetes.io/service-name=<svc>` |
| Test the endpoint yourself | `kubectl exec <p> -- wget -qO- -T 1 localhost:8080/readyz` |
| Pod's Ready condition | `kubectl get pod <p> -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}'` |
| Field docs | `kubectl explain pod.spec.containers.livenessProbe` |

---

## 13. Quiz and Interview Questions

### Self-check quiz

1. What does each of the three probes ask, and what happens when it fails?
2. A Pod is `Running` but `0/1` READY. Does it get traffic? Is it restarted?
3. Liveness: `periodSeconds: 10`, `failureThreshold: 3`. About how long until a stuck container is restarted?
4. Why use a startup probe instead of a long `initialDelaySeconds`?
5. Why shouldn't a liveness probe check the database?
6. What's the default `timeoutSeconds`, and why does it matter?
7. Which probes may have `successThreshold` greater than 1?
8. Which HTTP status codes count as healthy for an `httpGet` probe?

<details>
<summary>Answers</summary>

1. Startup: "finished starting?" (failure → restart; liveness and readiness wait for it). Liveness: "alive or stuck?" (failure → restart). Readiness: "can you serve now?" (failure → removed from Service endpoints, no restart).
2. No traffic from Services, and no restart.
3. About 30 seconds (3 × 10s).
4. A startup probe only delays checks until the app has started, then fast liveness checks take over. A long `initialDelaySeconds` delays detection on every start and gives no flexibility for faster or slower starts.
5. If the database goes down, every Pod restarts, which can't fix the database and turns a blip into a cascading outage.
6. 1 second. Slow health endpoints (especially under load) fail their probes and cause restarts or lost traffic.
7. Only readiness. Liveness and startup must use 1.
8. 200–399.

</details>

### 🎤 Interview questions

- Explain liveness, readiness and startup probes. When would you use each?
- What's the difference between a container crashing and failing a liveness probe?
- How do readiness probes make rolling updates and Services safer?
- Tell me about a way health probes can make an outage worse. How do you prevent it?
- What would you put in `/livez` vs `/readyz` for a typical API?
- A Java app takes 90 seconds to start and keeps getting restarted during start-up. How do you fix it?
- A Pod's RESTARTS count keeps climbing but its logs show no errors. How do you investigate?

---

➡️ **Next:** Day 25: RBAC: who can do what in your cluster.
