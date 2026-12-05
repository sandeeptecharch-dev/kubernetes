# Day 15: Ingress 🚪

> You have 10 apps. Do you buy 10 cloud load balancers? No. You put **one front door** in front of all of them and route by host name and path: `shop.example.com`, `example.com/api`, with HTTPS in one place. That front door is **Ingress**. Today you install an Ingress controller, route traffic by host and path, add TLS, and learn why the most famous controller was **retired in 2026** and what replaces it.

⏱️ **Time:** about 2 hours · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** intermediate

🏠 [Course home](../README.md) · ⬅️ [Day 14: CoreDNS & Service Discovery](../module-14-coredns-service-discovery/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: one load balancer per app](#1-the-problem-one-load-balancer-per-app)
2. [Ingress = rules + a controller](#2-ingress--rules--a-controller)
3. [Anatomy of an Ingress](#3-anatomy-of-an-ingress)
4. [Host and path routing](#4-host-and-path-routing)
5. [IngressClass: which controller?](#5-ingressclass-which-controller)
6. [TLS: HTTPS at the front door](#6-tls-https-at-the-front-door)
7. [Annotations: the controller-specific extras](#7-annotations-the-controller-specific-extras)
8. [The ingress-nginx retirement and Gateway API](#8-the-ingress-nginx-retirement-and-gateway-api)
9. [Following one request](#9-following-one-request)
10. [Hands-on labs](#10-hands-on-labs)
11. [Break and fix](#11-break-and-fix)
12. [Ingress debugging checklist](#12-ingress-debugging-checklist)
13. [Commands cheat sheet](#13-commands-cheat-sheet)
14. [Quiz and interview questions](#14-quiz-and-interview-questions)

---

## Files in This Folder

```
module-15-ingress/
├── README.md                             ← you are here
├── kind-configs/
│   └── kind-ingress.yaml                 ← cluster mapping localhost:8080/8443 to the controller
├── manifests/
│   ├── 00-namespace.yaml                 ← namespace "day15" for all labs
│   ├── 01-apps.yaml                      ← shop, api, blog + a "notfound" fallback app
│   ├── 02-ingress-hosts.yaml             ← route by host name
│   ├── 03-ingress-paths.yaml             ← route by path (/ and /api)
│   ├── 04-ingress-default-backend.yaml   ← fallback for unmatched requests
│   └── 05-ingress-tls.yaml               ← HTTPS with a TLS Secret
├── broken/                               ← 4 routing mysteries (section 11)
│   ├── 01-wrong-ingressclass.yaml
│   ├── 02-wrong-service-port.yaml
│   ├── 03-exact-path.yaml
│   └── 04-missing-tls-secret.yaml
└── scripts/
    ├── install-traefik.sh                ← installs the Traefik Ingress controller with Helm
    ├── make-cert.sh                      ← self-signed TLS certificate → Kubernetes Secret
    └── test-routes.sh                    ← sends requests and shows which app answered
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-15-ingress`

> 🧰 You need **Helm** for the controller install: [helm.sh/docs/intro/install](https://helm.sh/docs/intro/install/). And `curl` + `openssl` on your laptop.

---

## 1. The Problem: One Load Balancer per App

On Day 10, a `LoadBalancer` Service gave one app a public IP. Now your startup grows:

```
shop     → LoadBalancer → 34.1.1.1    💰
api      → LoadBalancer → 34.1.1.2    💰
blog     → LoadBalancer → 34.1.1.3    💰
admin    → LoadBalancer → 34.1.1.4    💰
...10 apps = 10 load balancers, 10 IPs, 10 DNS records, 10 certificates
```

Problems:

| Problem | Why it hurts |
|---|---|
| 💰 Cost | Each cloud load balancer is billed by the hour |
| 🔢 Many IPs | Users want `example.com/api`, not a separate IP per app |
| 🔐 TLS everywhere | Every app has to manage its own HTTPS certificate |
| 🧭 No smart routing | A Service can't say "`/api` goes here, `/` goes there" |

What you want: **one** entry point that reads each HTTP request and sends it to the right Service.

```
                         ┌──▶ shop   (shop.example.com)
Internet ──▶ ONE door ───┼──▶ api    (example.com/api)
           (HTTPS here)  └──▶ blog   (blog.example.com)
```

---

## 2. Ingress = Rules + a Controller

This is the part everyone misses at first. Ingress has **two pieces**:

| Piece | What it is | Who provides it |
|---|---|---|
| **Ingress resource** | A YAML object with routing **rules**: "this host/path → that Service" | You write it |
| **Ingress controller** | A real reverse proxy running in Pods that **reads** those rules and routes traffic | You (or your cloud) **install** it |

> ⚠️ Kubernetes does **not** ship an Ingress controller. Create an Ingress in a cluster with no controller and **nothing happens**: no error, no traffic.

### 🏨 Think of a hotel reception

| Hotel | Kubernetes |
|---|---|
| The hotel's one main entrance | The controller's single IP / load balancer |
| The receptionist | The **Ingress controller** (Traefik, HAProxy, Envoy, ...) |
| The guest list: "Mr Sharma → Room 204" | The **Ingress** rules |
| Guest names | Host names (`shop.example.com`) |
| "Restaurant on floor 1, gym on floor 3" | Paths (`/`, `/api`) |
| Checking ID at the door | TLS termination |
| Rooms | Services → Pods |

Without a receptionist, the guest list is just paper.

### Popular controllers

| Controller | Notes |
|---|---|
| **Traefik** | Simple, popular, supports Ingress and Gateway API. **Used in this module** |
| **HAProxy Ingress**, **Contour**, **Kong**, **Envoy Gateway**, **NGINX Ingress Controller (by F5/NGINX)** | Other widely used options |
| **AWS Load Balancer Controller**, **Azure Application Gateway (AGIC)**, **GKE Ingress** | Cloud versions: each Ingress becomes a cloud load balancer |
| ~~community **ingress-nginx**~~ | ❌ **Retired in March 2026** (section 8). You'll still see it in old tutorials |

---

## 3. Anatomy of an Ingress

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: by-path
  namespace: day15
spec:
  ingressClassName: traefik        # 1. WHICH controller handles this
  tls:                             # 2. (optional) HTTPS for these hosts
    - hosts: [app.techudaan.local]
      secretName: app-tls
  defaultBackend:                  # 3. (optional) where unmatched requests go
    service: { name: notfound, port: { number: 80 } }
  rules:                           # 4. the routing table
    - host: app.techudaan.local    #    match on the Host header
      http:
        paths:
          - path: /api             #    match on the URL path
            pathType: Prefix
            backend:
              service:
                name: api          #    send to this Service...
                port:
                  number: 80       #    ...on this Service port
```

| Field | Notes |
|---|---|
| `ingressClassName` | Must match an `IngressClass` in the cluster (`kubectl get ingressclass`) |
| `rules[].host` | Optional. Leave it out to match **any** host. Wildcards like `*.example.com` are allowed |
| `paths[].pathType` | **Required**: `Prefix`, `Exact` or `ImplementationSpecific` (next section) |
| `backend.service.port` | A **Service** port (`number` or `name`), not the container port |
| Namespace | An Ingress can only send traffic to Services in **its own namespace** |

---

## 4. Host and Path Routing

### By host name

```
shop.techudaan.local  ──▶ shop
blog.techudaan.local  ──▶ blog
```

Every HTTP request carries a `Host:` header. The controller reads it and picks the rule. Many websites, **one IP**.

### By path

```
app.techudaan.local/          ──▶ shop
app.techudaan.local/api/...   ──▶ api
```

### pathType: the rules of matching

| pathType | `path: /api` matches | Doesn't match |
|---|---|---|
| **Prefix** | `/api`, `/api/`, `/api/orders`, `/api/v1/users` | `/apix`, `/ap` (matching is by whole path **segments**) |
| **Exact** | only `/api` | `/api/`, `/api/orders` ([Broken #3](#11-break-and-fix)) |
| **ImplementationSpecific** | depends on the controller | avoid unless you know why |

When several paths match, the **longest** one wins, so `/api` beats `/`.

> 💡 The Service gets the **full original path**. A request for `/api/orders` reaches the api app as `/api/orders`, not `/orders`. Rewriting paths is a controller-specific feature (section 7).

---

## 5. IngressClass: Which Controller?

A cluster can run more than one controller (say, a public one and an internal one). An **IngressClass** names each one:

```bash
kubectl get ingressclass
# NAME      CONTROLLER                      ...
# traefik   traefik.io/ingress-controller
```

Each Ingress says which class it wants with `ingressClassName`. A controller **ignores** Ingresses for other classes.

| Situation | What happens |
|---|---|
| `ingressClassName: traefik` and Traefik is installed | ✅ Routed |
| `ingressClassName: nginx` but no nginx controller | ❌ **Ignored**. No error, just 404 ([Broken #1](#11-break-and-fix)) |
| No `ingressClassName` and one IngressClass is marked **default** | Uses the default |
| No `ingressClassName` and **no** default | Usually ignored |

> 💡 Our install script does **not** mark Traefik as the default, on purpose: you'll always write `ingressClassName`, which is the habit real teams want.

---

## 6. TLS: HTTPS at the Front Door

```yaml
spec:
  tls:
    - hosts: [secure.techudaan.local]
      secretName: secure-techudaan-tls     # a Secret of type kubernetes.io/tls (Day 12)
```

```
Browser ══HTTPS══▶ Ingress controller ──HTTP──▶ Service ──▶ Pods
                   (decrypts here: "TLS termination")
```

- The certificate lives in **one** place: a TLS Secret in the same namespace as the Ingress.
- Apps stay simple: they don't handle HTTPS at all.
- If the Secret is missing or wrong, most controllers fall back to a built-in **self-signed** certificate, and browsers warn ([Broken #4](#11-break-and-fix)).

> 🔁 **In real life**, nobody creates certificates by hand. **cert-manager** watches your Ingresses, gets free certificates from **Let's Encrypt**, stores them in Secrets and renews them before they expire.

---

## 7. Annotations: the Controller-Specific Extras

The Ingress API only covers the basics: hosts, paths, TLS, a default backend. Everything else (redirect HTTP to HTTPS, rewrite paths, rate limits, auth, timeouts, CORS, canary releases) was added by **each controller its own way**, usually through **annotations** (Day 11):

```yaml
metadata:
  annotations:
    nginx.ingress.kubernetes.io/rewrite-target: /       # ingress-nginx only
    traefik.ingress.kubernetes.io/router.middlewares: ... # Traefik only
```

> ⚠️ **Annotations don't travel.** Move an Ingress to a different controller and those features silently stop working. This lock-in is one of the main reasons the Kubernetes community built Gateway API (next section).

---

## 8. The ingress-nginx Retirement and Gateway API

### What happened

For years, the community **ingress-nginx** controller was the default choice; around half of all clusters ran it. But it was maintained by a handful of volunteers, and its power features (like injecting raw NGINX config through annotations) led to serious security vulnerabilities, including the "IngressNightmare" bugs found in 2025.

| Date | Event |
|---|---|
| Nov 2025 | Kubernetes SIG Network and the Security Response Committee announce the retirement |
| **March 2026** | Maintenance ends: **no more releases, bug fixes or security patches** |
| Now | Existing installs still run, but any new vulnerability stays unfixed |

> 🎓 **Lesson for your career:** check that the tools you depend on are actively maintained. "Everyone uses it" isn't a security guarantee.

> 📛 Don't confuse it with the **NGINX Ingress Controller by F5/NGINX** (`nginxinc/kubernetes-ingress`), a separate product that is still maintained.

### Ingress is frozen; Gateway API is the future

The **Ingress API itself** is stable and still works everywhere, but the Kubernetes project has **frozen** it: no new features. The recommended successor is **Gateway API**:

| | Ingress | Gateway API |
|---|---|---|
| Status | Stable, **frozen** | GA (v1), actively developed |
| Objects | One: `Ingress` | Several, split by role: `GatewayClass`, `Gateway` (the door), `HTTPRoute` (the routes) |
| Who owns what | One object for everyone | Platform team owns the Gateway; app teams own their routes |
| Header matching, traffic splitting, canary | Annotations (controller-specific) | **Built into the standard** |
| Protocols | HTTP/HTTPS | HTTP, HTTPS, gRPC, TCP, UDP (some still experimental) |

So why learn Ingress? Because thousands of existing clusters, Helm charts and job interviews still use it, and Gateway API builds directly on the same ideas. **Gateway API is the next module.**

---

## 9. Following One Request

`curl https://app.techudaan.local/api/orders` on a cloud cluster:

```
1. DNS: app.techudaan.local → the controller's load balancer IP
2. Cloud LB → a NodePort → an Ingress controller Pod (e.g. Traefik)
3. Controller decrypts TLS with the cert from the Secret
4. Reads Host: app.techudaan.local and path /api/orders
5. Matches rule: host app.techudaan.local, Prefix /api → Service api:80
6. Picks a ready api Pod (from the Service's EndpointSlices) and forwards the request
7. The api Pod answers; the response goes back the same way
```

> 💡 Most controllers send traffic **straight to Pod IPs** from the EndpointSlices instead of through the Service's ClusterIP. The Service is still what defines **which** Pods.

On our kind cluster, step 1–2 is: `localhost:8080` → kind port mapping → NodePort `30080` → Traefik.

---

## 10. Hands-on Labs

### Before you start

Create a cluster with the port mappings (any cluster works for most labs, but this one lets your laptop reach the controller):

```bash
kind create cluster --name techudaan-ingress --config kind-configs/kind-ingress.yaml
kubectl apply -f manifests/00-namespace.yaml -f manifests/01-apps.yaml
kubectl config set-context --current --namespace=day15   # so you can skip -n day15
kubectl get pods,svc
```

✅ **Expected:** `shop`, `api`, `blog` (2 Pods each), `notfound` (1 Pod), and 4 Services on port 80.

> 🌐 **About the host names:** `*.techudaan.local` names don't exist on the internet. Instead of editing `/etc/hosts`, the labs use `curl --resolve host:port:127.0.0.1`, which tells curl where to send the request while keeping the right `Host` header.

---

### Lab 1: An Ingress without a controller does nothing

```bash
kubectl apply -f manifests/02-ingress-hosts.yaml
kubectl get ingress
curl -s -m 3 --resolve shop.techudaan.local:8080:127.0.0.1 http://shop.techudaan.local:8080 || echo "❌ nothing is listening"
```

✅ **Expected:** the Ingress exists, its `ADDRESS` column is empty, and curl fails. **Rules without a controller are just paper.** 📄

---

### Lab 2: Install the Traefik controller

```bash
bash scripts/install-traefik.sh
```

✅ **Expected:** a `traefik` Pod Running in namespace `traefik`, a NodePort Service using `30080`/`30443`, and an IngressClass named `traefik`.

```bash
curl -i http://localhost:8080
```

✅ **Expected:** `404 page not found`. That's **good news**: the request reached Traefik, it just didn't match any rule for host `localhost`.

---

### Lab 3: Route by host name

The `by-host` Ingress from Lab 1 is now picked up by Traefik:

```bash
curl -s --resolve shop.techudaan.local:8080:127.0.0.1 http://shop.techudaan.local:8080
curl -s --resolve blog.techudaan.local:8080:127.0.0.1 http://blog.techudaan.local:8080
```

✅ **Expected:** `SHOP: welcome to the TechUdaan store`, then `BLOG: latest posts from TechUdaan`. **Same IP, same port, different apps**, chosen by the `Host` header.

See the header doing the work:

```bash
curl -s -H "Host: blog.techudaan.local" http://localhost:8080
```

✅ **Expected:** the blog, even though you called `localhost`.

---

### Lab 4: Route by path

```bash
kubectl apply -f manifests/03-ingress-paths.yaml
bash scripts/test-routes.sh
```

✅ **Expected** (look at the `app.techudaan.local` lines):

| Path | Goes to | Why |
|---|---|---|
| `/` | shop | matches `/` |
| `/api` | api | `/api` is the longest match |
| `/api/orders` | api | `Prefix` matches whole segments under `/api` |
| `/apix` | **shop** | `/apix` is not inside `/api`, so it falls back to `/` |

🤔 **Think:** why does `/apix` go to the shop and not to the api?

---

### Lab 5: A friendly fallback (defaultBackend)

```bash
bash scripts/test-routes.sh | grep random
kubectl apply -f manifests/04-ingress-default-backend.yaml
bash scripts/test-routes.sh | grep random
```

✅ **Expected:** before: `404 page not found` (Traefik's own). After: `404: no route matched...` from the `notfound` app. Real sites use this for a branded error page.

> 💡 Precisely: `defaultBackend` handles requests that match no rule **in that Ingress**. How controllers combine default backends from several Ingresses varies, so most teams keep exactly one.

---

### Lab 6: HTTPS with TLS

```bash
bash scripts/make-cert.sh
kubectl apply -f manifests/05-ingress-tls.yaml
curl -sk --resolve secure.techudaan.local:8443:127.0.0.1 https://secure.techudaan.local:8443
```

✅ **Expected:** the shop page, over HTTPS. (`-k` accepts our self-signed certificate.)

Check **which** certificate the controller presented:

```bash
curl -vk --resolve secure.techudaan.local:8443:127.0.0.1 https://secure.techudaan.local:8443 2>&1 | grep -E "subject:|issuer:"
```

✅ **Expected:** `subject: CN=secure.techudaan.local; O=TechUdaan Lab`. Your certificate, from your Secret.

---

### Lab 7: Watch the controller

```bash
kubectl get ingress
kubectl describe ingress by-path
kubectl logs -n traefik deploy/traefik --tail=20
```

✅ **Expected:** `describe` lists each rule and the **Pod IPs** behind each backend. Traefik's logs show it noticing your Ingresses.

Now scale the api and look again:

```bash
kubectl scale deployment api --replicas=4
kubectl describe ingress by-path | grep -A3 "/api"
```

✅ **Expected:** 4 backend IPs for `/api`. The controller tracks the Pods automatically, like a Service does.

---

### Clean up

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace day15
helm uninstall traefik -n traefik     # optional: keep it for the Gateway API day
kind delete cluster --name techudaan-ingress    # when you're done
```

---

## 11. Break and Fix

Setup (with Traefik installed from Lab 2):

```bash
kubectl apply -f manifests/00-namespace.yaml -f manifests/01-apps.yaml
```

| # | File | Test with | Symptom |
|---|---|---|---|
| 1 | `01-wrong-ingressclass.yaml` | `curl -s --resolve deals.techudaan.local:8080:127.0.0.1 http://deals.techudaan.local:8080` | `404 page not found` forever |
| 2 | `02-wrong-service-port.yaml` | same, host `orders.techudaan.local` | An error instead of the shop page |
| 3 | `03-exact-path.yaml` | `.../v2` vs `.../v2/products` on host `v2.techudaan.local` | `/v2` works, `/v2/products` is 404 |
| 4 | `04-missing-tls-secret.yaml` | `curl -vk --resolve pay.techudaan.local:8443:127.0.0.1 https://pay.techudaan.local:8443` | Certificate is `TRAEFIK DEFAULT CERT` |

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 Wrong IngressClass.** `ingressClassName: nginx`, copied from an old ingress-nginx tutorial. There's no controller for class `nginx`, so Traefik ignores it. No error, no `ADDRESS`. Check `kubectl get ingressclass` and change it to `traefik`. This is very common during the move away from ingress-nginx.

**#2 Wrong Service port.** The Ingress points at port `5678`, but the `shop` **Service** only has port `80` (5678 is the **container** port). Ingress backends always use a **Service** port. `kubectl get svc shop` shows the right one. Traefik's logs mention the missing port. Change it to `number: 80` (or `name: http`).

**#3 Exact path.** `pathType: Exact` matches `/v2` and nothing else. Use `pathType: Prefix` to include everything under `/v2/`.

**#4 Missing TLS Secret.** The Secret `pay-tls` doesn't exist, so Traefik falls back to its built-in self-signed certificate. Create the right Secret:

```bash
bash scripts/make-cert.sh pay.techudaan.local pay-tls
```

Then check the certificate again. Also remember: the TLS Secret must be in the **same namespace** as the Ingress.

</details>

---

## 12. Ingress Debugging Checklist

"My site returns 404 / 502 / the wrong app." Go top to bottom:

| # | Check | Command |
|---|---|---|
| 1 | Is a controller running? | `kubectl get pods -A -l app.kubernetes.io/name=traefik` (or your controller's label) |
| 2 | Does the IngressClass exist and match? | `kubectl get ingressclass` vs `ingressClassName` |
| 3 | Is the request reaching the controller? | `curl -i http://<controller-address>` → the controller's own 404 means yes |
| 4 | Is the `Host` header what the rule expects? | `curl -H "Host: <host>" ...` |
| 5 | Does the path and `pathType` match? | `kubectl describe ingress <name>` |
| 6 | Does the backend Service exist, in the **same namespace**, on that **Service port**? | `kubectl get svc <name>` |
| 7 | Does the Service have ready endpoints? | `kubectl get endpointslices -l kubernetes.io/service-name=<svc>` |
| 8 | Does the app answer directly? | `kubectl port-forward svc/<svc> 9000:80` then `curl localhost:9000` |
| 9 | What does the controller say? | `kubectl logs -n <controller-ns> deploy/<controller>` |
| 10 | TLS: right Secret, right namespace, right host in the cert? | `kubectl get secret <name>`, `curl -vk ...` |

---

## 13. Commands Cheat Sheet

| Task | Command |
|---|---|
| List Ingresses | `kubectl get ingress` (short: `kubectl get ing`) |
| Rules and backends | `kubectl describe ingress <name>` |
| Available classes | `kubectl get ingressclass` |
| Quick Ingress (labs) | `kubectl create ingress shop --class=traefik --rule="shop.example.com/*=shop:80"` |
| TLS Secret | `kubectl create secret tls <name> --cert=tls.crt --key=tls.key` |
| Test a host without DNS | `curl --resolve <host>:<port>:127.0.0.1 http://<host>:<port>/path` |
| Fake the Host header | `curl -H "Host: <host>" http://localhost:8080` |
| See the certificate | `curl -vk https://... 2>&1 \| grep -E "subject:\|issuer:"` |
| Controller logs | `kubectl logs -n traefik deploy/traefik` |
| Field docs | `kubectl explain ingress.spec.rules.http.paths` |
| Is ingress-nginx still installed? | `kubectl get pods -A -l app.kubernetes.io/name=ingress-nginx` |

---

## 14. Quiz and Interview Questions

### Self-check quiz

1. What are the two parts of Ingress, and which one does Kubernetes provide?
2. Why use one Ingress instead of a LoadBalancer Service per app?
3. With `pathType: Prefix` and `path: /api`, which of these match: `/api`, `/api/orders`, `/apix`?
4. Two rules match a request: `/` and `/api`. Which wins?
5. An Ingress has `ingressClassName: nginx`, but only Traefik is installed. What happens?
6. Where does the TLS certificate for an Ingress live?
7. Why don't annotations from one controller work on another?
8. What happened to the community ingress-nginx controller, and what's the recommended successor to the Ingress API?

<details>
<summary>Answers</summary>

1. The Ingress resource (rules) and the Ingress controller (the proxy). Kubernetes only provides the resource; you install a controller.
2. One entry point, one IP and one place for TLS, instead of paying for and managing a load balancer per app. Plus host and path routing.
3. `/api` and `/api/orders`. Not `/apix`: Prefix matches whole path segments.
4. `/api`: the longest match wins.
5. Traefik ignores it. No error, the requests get 404.
6. In a Secret of type `kubernetes.io/tls`, in the same namespace as the Ingress.
7. They're controller-specific extensions, not part of the Ingress standard.
8. It was retired in March 2026: no more releases or security patches. Gateway API is the recommended successor; the Ingress API is frozen.

</details>

### 🎤 Interview questions

- What's the difference between a Service of type LoadBalancer and an Ingress?
- What is an Ingress controller? Name a few. How do you choose one?
- How does TLS termination work with Ingress? How would you automate certificates?
- You applied an Ingress and get 404. Walk me through your troubleshooting.
- What is an IngressClass, and why might a cluster have more than one?
- The community ingress-nginx controller was retired. How would you plan a migration for a company that uses it?
- What problems does Gateway API solve that Ingress doesn't?

---

➡️ **Next:** Day 16: Gateway API: the modern way to route traffic into Kubernetes.
