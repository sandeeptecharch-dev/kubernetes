# Day 12: ConfigMaps and Secrets 🔧🔐

> Build the image **once**. Run it in dev, staging and prod with different settings, and never put a password inside it. That's what **ConfigMaps** (settings) and **Secrets** (passwords, keys, tokens) are for. Today you learn both, how apps read them, what happens when you change them, and the base64 trap that catches every beginner.

⏱️ **Time:** about 2 hours · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** beginner

🏠 [Course home](../README.md) · ⬅️ [Day 11: Labels, Selectors & Annotations](../module-11-labels-selectors-annotations/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: settings baked into the image](#1-the-problem-settings-baked-into-the-image)
2. [ConfigMaps: settings outside the image](#2-configmaps-settings-outside-the-image)
3. [Creating a ConfigMap: 4 ways](#3-creating-a-configmap-4-ways)
4. [Using a ConfigMap: env vars or files](#4-using-a-configmap-env-vars-or-files)
5. [What happens when you change a ConfigMap?](#5-what-happens-when-you-change-a-configmap)
6. [Secrets: for the sensitive stuff](#6-secrets-for-the-sensitive-stuff)
7. [base64 is NOT encryption](#7-base64-is-not-encryption)
8. [Keeping Secrets actually safe](#8-keeping-secrets-actually-safe)
9. [ConfigMap vs Secret](#9-configmap-vs-secret)
10. [Hands-on labs](#10-hands-on-labs)
11. [Break and fix](#11-break-and-fix)
12. [Commands cheat sheet](#12-commands-cheat-sheet)
13. [Quiz and interview questions](#13-quiz-and-interview-questions)

---

## Files in This Folder

```
module-12-configmaps-secrets/
├── README.md                          ← you are here
├── manifests/
│   ├── 00-namespace.yaml              ← namespace "day12" for all labs
│   ├── 01-configmap-settings.yaml     ← key/value settings (become env vars)
│   ├── 02-configmap-files.yaml        ← whole files: index.html, app.properties
│   ├── 03-pod-env.yaml                ← reads settings as env vars (one key + all keys)
│   ├── 04-web-deployment.yaml         ← nginx using env vars AND mounted files + Service + client
│   ├── 05-secret.yaml                 ← database credentials (fake lab values)
│   ├── 06-pod-secret.yaml             ← reads a Secret as an env var and as files
│   └── 07-immutable-configmap.yaml    ← a ConfigMap that can't be edited
├── broken/                            ← 4 config mistakes to debug (section 11)
│   ├── 01-missing-configmap.yaml
│   ├── 02-wrong-key.yaml
│   ├── 03-secret-plain-text.yaml
│   └── 04-subpath-no-update.yaml
└── scripts/
    ├── decode-secret.sh               ← decodes a whole Secret in one go (why base64 ≠ security)
    └── config-watch.sh                ← shows env var vs mounted file while you edit a ConfigMap
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-12-configmaps-secrets`

---

## 1. The Problem: Settings Baked Into the Image

A student team builds a shop app. The settings live in the code:

```python
DB_HOST     = "localhost"
DB_PASSWORD = "admin123"          # 😱
PAYMENT_URL = "https://sandbox.payments.example"
LOG_LEVEL   = "debug"
```

Then it goes to production:

```
❌ Need a different DB host for prod     → change code, rebuild the image
❌ Need a different payment URL          → rebuild again
❌ Want LOG_LEVEL=info in prod only      → a separate image per environment
❌ The password is in Git and in the image → anyone with the image has it
```

The rule real teams follow (it's one of the **Twelve-Factor App** principles):

> **Build once. Configure per environment.** The image is identical in dev, staging and prod. Only the configuration changes.

```
              ┌──────────── same image: shop:2.4.1 ────────────┐
              │                                                  │
   dev         staging                                        prod
   ConfigMap   ConfigMap                                      ConfigMap
   LOG=debug   LOG=info                                       LOG=warn
   Secret      Secret                                         Secret
   (test DB)   (staging DB)                                   (real DB)
```

---

## 2. ConfigMaps: Settings Outside the Image

A **ConfigMap** is a Kubernetes object that stores **non-sensitive** configuration as key/value pairs.

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: shop-settings
data:
  APP_MODE: "production"
  LOG_LEVEL: "info"
  FEATURE_UPI: "true"
```

### 📺 Think of a TV remote's settings menu

The TV (the **image**) is the same in every home. Each family sets brightness, language and volume in the **settings menu** (the **ConfigMap**). Nobody opens the TV and re-solders it to change the language.

And the Wi-Fi password you type in? You'd want that hidden, not shown on screen for everyone. That's a **Secret**.

Key facts:

- Values are always **strings**. Quote numbers and booleans: `"20"`, `"true"`.
- A value can be a whole **file**: an HTML page, a `.properties` file, an nginx config.
- Max size: **1 MiB** per ConfigMap. Big files belong in a volume or object storage.
- A Pod can only use ConfigMaps from its **own namespace**.

---

## 3. Creating a ConfigMap: 4 Ways

| Way | Command | Good for |
|---|---|---|
| **YAML file** | `kubectl apply -f 01-configmap-settings.yaml` | ✅ Real projects (lives in Git) |
| **Literals** | `kubectl create configmap app --from-literal=LOG_LEVEL=info --from-literal=MODE=prod` | Quick tests |
| **A file** | `kubectl create configmap site --from-file=index.html` | Turning a real file into a ConfigMap |
| **An env file** | `kubectl create configmap app --from-env-file=app.env` | Existing `.env` files (`KEY=value` per line) |

> 💡 **Best of both:** generate the YAML with a command, then save it to Git:
>
> ```bash
> kubectl create configmap site --from-file=index.html --dry-run=client -o yaml > site-configmap.yaml
> ```

---

## 4. Using a ConfigMap: Env Vars or Files

### A) As environment variables

```yaml
env:                                  # ONE key, with a name you choose
  - name: THEME
    valueFrom:
      configMapKeyRef:
        name: shop-settings
        key: APP_COLOR
envFrom:                              # ALL keys, same names
  - configMapRef:
      name: shop-settings
```

### B) As files (a volume)

```yaml
volumes:
  - name: site
    configMap:
      name: shop-files                # every key becomes a file
containers:
  - volumeMounts:
      - name: site
        mountPath: /usr/share/nginx/html   # index.html appears here
```

The key `index.html` becomes the file `/usr/share/nginx/html/index.html`. The key `app.properties` becomes `app.properties`.

### Which one?

| | Environment variables | Files (volume) |
|---|---|---|
| Best for | Small settings: `LOG_LEVEL`, `APP_MODE` | Whole config files: `nginx.conf`, `app.properties`, HTML |
| App reads it | `os.getenv("LOG_LEVEL")` | Opens a file |
| Updates while running | ❌ Never. Restart needed | ✅ Yes, after a short delay (next section) |
| Missing ConfigMap | Pod won't start | Pod won't start |

---

## 5. What Happens When You Change a ConfigMap?

This surprises everyone. It depends on **how** the Pod uses it:

| Used as | After `kubectl apply` of a changed ConfigMap |
|---|---|
| Environment variable | **Nothing changes.** Env vars are set once, when the container starts |
| Mounted volume | The file updates **by itself**, usually within about a minute (the kubelet syncs it) |
| Mounted with `subPath` | **Never updates** ([Broken #4](#11-break-and-fix)) |
| Immutable ConfigMap | You can't change it at all: delete and recreate |

Even when the **file** updates, the **app** may not notice. nginx serves a changed HTML file straight away, but many apps read their config only at startup.

**The reliable way** to apply a config change: restart the Pods with a rolling update (Day 9):

```bash
kubectl rollout restart deployment/web
```

> 💡 Many teams put a **version in the ConfigMap name** (`shop-settings-v2`) and update the Deployment to point at it. Changing the template triggers a normal rollout, and rolling back to the old version also brings the old config back. Helm and Kustomize can do this for you.

---

## 6. Secrets: For the Sensitive Stuff

A **Secret** looks almost the same as a ConfigMap, but it's meant for sensitive data: passwords, API keys, tokens, TLS certificates.

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: db-credentials
type: Opaque
stringData:                     # you write plain text...
  DB_USER: "shop_app"
  DB_PASSWORD: "lab-only-Pa55word"
```

```yaml
# ...Kubernetes stores it base64-encoded under "data":
data:
  DB_PASSWORD: bGFiLW9ubHktUGE1NXdvcmQ=
```

| Field | You write |
|---|---|
| `stringData` | Plain text. Easiest. Kubernetes encodes it for you |
| `data` | Values you've **already** base64-encoded yourself |

It's used exactly like a ConfigMap: `secretKeyRef` and `secretRef` for env vars, `secret:` for volumes.

What Kubernetes does **differently** for Secrets:

- `kubectl describe` shows the **size** of each value, not the value
- Secret volumes are kept in **memory** (tmpfs) on the node, never written to its disk
- A Secret is only sent to nodes that run a Pod which needs it
- You can lock them down separately with RBAC (who may read Secrets)

### Common Secret types

| `type` | Holds | Created with |
|---|---|---|
| `Opaque` | Anything: passwords, API keys | `kubectl create secret generic` |
| `kubernetes.io/tls` | A TLS certificate + key | `kubectl create secret tls` |
| `kubernetes.io/dockerconfigjson` | Login for a private image registry | `kubectl create secret docker-registry` |
| `kubernetes.io/basic-auth` | `username` + `password` | YAML |

---

## 7. base64 Is NOT Encryption

This is the most important line today. 🔑

```bash
echo -n "lab-only-Pa55word" | base64
# bGFiLW9ubHktUGE1NXdvcmQ=

echo "bGFiLW9ubHktUGE1NXdvcmQ=" | base64 -d
# lab-only-Pa55word
```

base64 is like writing a message in **another alphabet**. Anyone can switch it back. There is **no key**. It exists so that binary data (like a certificate) can be stored as text, not to hide anything.

So:

- ❌ A Secret YAML with `data:` in Git is the same as the **password in plain text** in Git
- ❌ Anyone who can run `kubectl get secret -o yaml` can read every password
- ❌ By default, Secrets are stored in etcd **unencrypted**, unless the cluster admin turns on **encryption at rest** (managed clouds offer this, often with a KMS key)

You'll prove it in [Lab 5](#lab-5-create-a-secret-and-decode-it) with one script.

---

## 8. Keeping Secrets Actually Safe

| Do | Why |
|---|---|
| ✅ Limit who can `get`/`list` Secrets with **RBAC** | Reading a Secret = reading the password |
| ✅ Turn on **encryption at rest** for etcd (or use a cloud KMS option) | A stolen etcd backup shouldn't leak passwords |
| ✅ Keep real Secret values **out of Git** | Git history keeps them forever |
| ✅ Use a secret manager in real projects: **External Secrets Operator**, **Sealed Secrets**, HashiCorp **Vault**, or your cloud's secret store | The real value lives in a vault; Kubernetes just gets a copy |
| ✅ Prefer **files** over env vars for very sensitive values | Env vars leak more easily into logs, crash dumps and child processes |
| ❌ Don't put secrets in ConfigMaps, labels, annotations or the image | None of them are meant for secrets |
| ❌ Don't `echo $DB_PASSWORD` in your app's startup logs | Logs are read by many people and tools |

> 🎓 For this course, fake passwords in YAML are fine. In a job, the first question in a code review will be: "Where does this Secret come from?"

---

## 9. ConfigMap vs Secret

| | ConfigMap | Secret |
|---|---|---|
| For | Non-sensitive settings and files | Passwords, keys, tokens, certificates |
| Stored as | Plain text | base64 (**not** encrypted by default) |
| Shown by `kubectl describe` | ✅ Values | ❌ Only sizes |
| Volume lives on the node in | Disk | Memory (tmpfs) |
| Max size | 1 MiB | 1 MiB |
| Used as env var | `configMapKeyRef` / `configMapRef` | `secretKeyRef` / `secretRef` |
| Used as volume | `configMap:` | `secret:` |
| Can be immutable | ✅ | ✅ |

**Quick test:** *Would it be a problem if this value showed up in a screenshot on LinkedIn?* Yes → Secret. No → ConfigMap.

---

## 10. Hands-on Labs

### Before you start

You need a running cluster from [Day 4](../module-04-kind-kubectl/README.md). Then:

```bash
kubectl apply -f manifests/00-namespace.yaml
kubectl config set-context --current --namespace=day12   # so you can skip -n day12
```

---

### Lab 1: Create ConfigMaps three ways

From YAML:

```bash
kubectl apply -f manifests/01-configmap-settings.yaml -f manifests/02-configmap-files.yaml
kubectl get configmaps
kubectl describe configmap shop-settings
```

From literals:

```bash
kubectl create configmap quick --from-literal=MODE=test --from-literal=RETRIES=3
kubectl get configmap quick -o yaml
```

From a file:

```bash
echo "Hello from a file" > hello.txt
kubectl create configmap from-file --from-file=hello.txt
kubectl get configmap from-file -o yaml
rm hello.txt
```

✅ **Expected:** in `from-file`, the **key** is the file name (`hello.txt`) and the **value** is its content. Notice `RETRIES` in `quick` became the string `"3"`.

> 💡 `kube-root-ca.crt` appears in every namespace. Kubernetes creates it so Pods can verify the API server.

---

### Lab 2: Settings as environment variables

```bash
kubectl apply -f manifests/03-pod-env.yaml
kubectl logs env-demo
```

✅ **Expected:**

```
--- one key, renamed ---
THEME=blue
--- all keys from shop-settings ---
APP_COLOR=blue
APP_MODE=production
FEATURE_UPI=true
LOG_LEVEL=info
MAX_CART_ITEMS=20
```

`THEME` is `APP_COLOR` under a new name (`configMapKeyRef`). The rest came in all at once (`envFrom`).

---

### Lab 3: Files from a ConfigMap

```bash
kubectl apply -f manifests/04-web-deployment.yaml
kubectl rollout status deployment/web
kubectl exec client -- curl -s http://web
```

✅ **Expected:** the HTML page with **"Theme: BLUE. This page came from a ConfigMap, not from the image."**

Look inside a Pod:

```bash
kubectl exec deploy/web -- ls -la /etc/shop
kubectl exec deploy/web -- cat /etc/shop/app.properties
kubectl exec deploy/web -- printenv APP_MODE LOG_LEVEL
```

✅ **Expected:** `index.html` and `app.properties` exist as files, and the settings are environment variables. Same image as any nginx; all the content came from Kubernetes.

> 👀 `ls -la` shows the files are **symlinks** into a hidden `..data` folder. That's how the kubelet swaps in new versions all at once (next lab).

Open it in your browser if you like:

```bash
kubectl port-forward svc/web 8080:80     # then open http://localhost:8080, Ctrl+C to stop
```

---

### Lab 4: Change the config: env vs files

In a **second terminal**:

```bash
bash scripts/config-watch.sh
# 10:01:05  pod=web-6d8f...   env APP_COLOR=blue     file Theme: BLUE
```

In the first terminal, change **both** ConfigMaps from blue to green:

```bash
kubectl patch configmap shop-settings -p '{"data":{"APP_COLOR":"green"}}'
kubectl get configmap shop-files -o yaml | sed -e 's/#1e3a8a/#166534/' -e 's/BLUE/GREEN/' | kubectl apply -f -
```

Watch the second terminal for up to 2 minutes.

✅ **Expected:**

- the **file** switches to `Theme: GREEN` by itself 🎉 (and `curl http://web` shows the green page)
- the **env var** stays `blue` 😐

Now restart the Pods:

```bash
kubectl rollout restart deployment/web
kubectl rollout status deployment/web
```

✅ **Expected:** new Pods, and now `APP_COLOR=green` too. **Env vars only change when the container restarts.**

---

### Lab 5: Create a Secret and decode it

```bash
kubectl apply -f manifests/05-secret.yaml
kubectl get secrets
kubectl describe secret db-credentials
```

✅ **Expected:** `describe` shows only sizes, like `DB_PASSWORD: 17 bytes`. Looks safe...

```bash
kubectl get secret db-credentials -o yaml
bash scripts/decode-secret.sh
```

✅ **Expected:**

```
DB_PASSWORD    stored: bGFiLW9ubHktUGE1NXdvcmQ=     decoded: lab-only-Pa55word
```

One command. **Anyone allowed to read Secrets can read every password.** That's why RBAC and encryption at rest matter.

Create one from the command line too (the value never touches a file):

```bash
kubectl create secret generic api-token --from-literal=TOKEN=abc123-lab-only
kubectl get secret api-token -o jsonpath='{.data.TOKEN}' | base64 -d; echo
```

---

### Lab 6: Use a Secret in a Pod

```bash
kubectl apply -f manifests/06-pod-secret.yaml
kubectl exec secret-demo -- printenv DB_USER
kubectl exec secret-demo -- ls -l /etc/db/
kubectl exec secret-demo -- cat /etc/db/DB_HOST
```

✅ **Expected:** `DB_USER` is an env var; `/etc/db` has one file per key, already **decoded** (the app reads plain text).

Where does the volume live?

```bash
kubectl exec secret-demo -- sh -c 'mount | grep /etc/db'
```

✅ **Expected:** `tmpfs`: the Secret is in **memory** on the node, never written to its disk.

And `describe` doesn't leak values:

```bash
kubectl describe pod secret-demo | grep -A6 Environment
```

✅ **Expected:** `DB_USER: <set to the key 'DB_USER' in secret 'db-credentials'>`. Not the value.

---

### Lab 7: Immutable ConfigMaps

```bash
kubectl apply -f manifests/07-immutable-configmap.yaml
kubectl patch configmap release-2026-12 -p '{"data":{"RELEASE":"hacked"}}'
```

✅ **Expected:** an error saying the field is immutable when `immutable` is set. To change it you must delete and recreate it, which is deliberate and visible.

> 💡 Large clusters use immutable ConfigMaps and Secrets for another reason: the kubelet stops watching them, which takes load off the API server.

---

### Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace day12
```

---

## 11. Break and Fix

```bash
kubectl apply -f manifests/00-namespace.yaml -f manifests/01-configmap-settings.yaml
```

| # | File | Symptom |
|---|---|---|
| 1 | `01-missing-configmap.yaml` | Pod status `CreateContainerConfigError` |
| 2 | `02-wrong-key.yaml` | The ConfigMap exists, but the Pod still shows `CreateContainerConfigError` |
| 3 | `03-secret-plain-text.yaml` | `apply` fails with a base64 error |
| 4 | `04-subpath-no-update.yaml` | The ConfigMap changes, the file in the Pod never does |

Your best friend today: `kubectl describe pod <name>` → **Events** at the bottom.

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 Missing ConfigMap.** Events: `configmap "orders-settings" not found`. The Pod waits for it rather than starting with missing config. Create it (`kubectl create configmap orders-settings --from-literal=MODE=prod`) and the kubelet starts the container automatically, no Pod restart needed. If a ConfigMap is truly optional, mark it with `optional: true`.

**#2 Wrong key.** Events: `couldn't find key LOGLEVEL in ConfigMap day12/shop-settings`. The key is `LOG_LEVEL`. Check with `kubectl get configmap shop-settings -o yaml`. Fix the key (Pod `env` can't be changed in place, so delete and recreate the Pod).

**#3 Plain text under `data:`.** Error: `illegal base64 data at input byte ...`. Values under `data:` must already be base64. Either encode it (`echo -n 'my-secret-key!' | base64`) or, simpler, change `data:` to **`stringData:`** and keep the plain text.

**#4 subPath never updates.** A volume mounted with `subPath` is a one-time copy: the kubelet's automatic updates don't reach it. Options:

- mount the **whole folder** without `subPath` (like `04-web-deployment.yaml`), so updates arrive
- or keep `subPath` and run `kubectl rollout restart deployment/banner` after each config change

`subPath` is still common (you can't mount a folder over `/etc` without hiding everything else in it), so remember: **subPath = restart to update**.

</details>

Clean up: `kubectl delete namespace day12`

---

## 12. Commands Cheat Sheet

| Task | Command |
|---|---|
| List | `kubectl get configmaps` · `kubectl get secrets` |
| Show a ConfigMap | `kubectl get configmap <name> -o yaml` |
| From literals | `kubectl create configmap <name> --from-literal=KEY=value` |
| From a file | `kubectl create configmap <name> --from-file=app.properties` |
| From a .env file | `kubectl create configmap <name> --from-env-file=app.env` |
| Generate YAML only | `... --dry-run=client -o yaml > file.yaml` |
| Generic Secret | `kubectl create secret generic <name> --from-literal=PASSWORD=...` |
| TLS Secret | `kubectl create secret tls <name> --cert=tls.crt --key=tls.key` |
| Registry login Secret | `kubectl create secret docker-registry <name> --docker-server=... --docker-username=... --docker-password=...` |
| Read one Secret value | `kubectl get secret <name> -o jsonpath='{.data.KEY}' \| base64 -d` |
| Change one key | `kubectl patch configmap <name> -p '{"data":{"KEY":"value"}}'` |
| Apply new env vars | `kubectl rollout restart deployment/<name>` |
| What a Pod sees | `kubectl exec <pod> -- printenv` · `kubectl exec <pod> -- cat /path/file` |

---

## 13. Quiz and Interview Questions

### Self-check quiz

1. Why shouldn't settings be built into the container image?
2. What are the two main ways a Pod can use a ConfigMap?
3. You change a ConfigMap that a Pod uses as **environment variables**. When does the Pod see the new value?
4. Same question, but the ConfigMap is **mounted as a volume** (no subPath).
5. Is a Secret encrypted? What is base64?
6. What's the difference between `data` and `stringData` in a Secret?
7. A Pod shows `CreateContainerConfigError`. Name two likely causes.
8. Why might you mark a ConfigMap `immutable: true`?

<details>
<summary>Answers</summary>

1. You'd need a different image per environment, and secrets would leak with the image. Build once, configure per environment.
2. As environment variables (`env` / `envFrom`) or as files (a volume).
3. Only after the container restarts (e.g. `kubectl rollout restart`).
4. The file updates by itself, usually within about a minute. The app may still need to re-read it.
5. Not by default. base64 is an encoding anyone can reverse. Use RBAC, encryption at rest and a secret manager.
6. `stringData` takes plain text; `data` takes values already base64-encoded.
7. The ConfigMap/Secret doesn't exist (or is in another namespace), or the referenced key doesn't exist.
8. To prevent accidental changes, and to reduce load because the kubelet stops watching it.

</details>

### 🎤 Interview questions

- What's the difference between a ConfigMap and a Secret? Is a Secret secure by default?
- How do you get a ConfigMap change into a running application? What are the options and trade-offs?
- Env vars or mounted files for configuration: which do you prefer, and why?
- How would you manage secrets for a production cluster? (Hint: RBAC, encryption at rest, External Secrets / Vault / Sealed Secrets, nothing real in Git.)
- A teammate committed a Secret YAML with a real password to GitHub. What do you do? *(Hint: deleting the file isn't enough. Rotate the password.)*
- How do you pull images from a private registry in Kubernetes?

---

➡️ **Next:** Day 13: Volumes and persistent storage: keeping data when Pods die.
