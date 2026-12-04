# Day 14: CoreDNS and Service Discovery 📒

> Your app calls `http://catalog` and it just works. Who answered that question? **CoreDNS**: the cluster's phone book. Today you look inside it: the records it serves, the config file that drives it, how a Pod's DNS settings work, how to watch every query live, and how to debug the famous "it's always DNS" outage.

⏱️ **Time:** about 2 hours · 💰 **Cost:** free (runs on kind) · 🎯 **Level:** intermediate

🏠 [Course home](../README.md) · ⬅️ [Day 13: Networking Fundamentals](../module-13-networking-fundamentals/README.md) · 📋 [Cheat sheet](../cheatsheets/kind-cluster-context.md)

---

## Contents

1. [The problem: how does an app find another app?](#1-the-problem-how-does-an-app-find-another-app)
2. [Two ways to discover Services](#2-two-ways-to-discover-services)
3. [Meet CoreDNS](#3-meet-coredns)
4. [The Corefile, line by line](#4-the-corefile-line-by-line)
5. [What records does CoreDNS serve?](#5-what-records-does-coredns-serve)
6. [A Pod's DNS settings: resolv.conf and ndots](#6-a-pods-dns-settings-resolvconf-and-ndots)
7. [dnsPolicy: 4 options](#7-dnspolicy-4-options)
8. [Following one lookup end to end](#8-following-one-lookup-end-to-end)
9. [DNS in production](#9-dns-in-production)
10. [Hands-on labs](#10-hands-on-labs)
11. [Break and fix](#11-break-and-fix)
12. [DNS debugging checklist](#12-dns-debugging-checklist)
13. [Commands cheat sheet](#13-commands-cheat-sheet)
14. [Quiz and interview questions](#14-quiz-and-interview-questions)

---

## Files in This Folder

```
module-14-coredns-service-discovery/
├── README.md                         ← you are here
├── manifests/
│   ├── 00-namespace.yaml             ← namespace "day14" for all labs
│   ├── 01-catalog.yaml               ← app + normal Service + headless Service (named port)
│   ├── 02-dnsutils.yaml              ← DNS toolbox Pod: nslookup, dig, host
│   ├── 03-externalname.yaml          ← a DNS alias to an outside name
│   ├── 04-dns-policies.yaml          ← same Pod with ClusterFirst, Default and None
│   └── 05-env-discovery.yaml         ← the old way: Services as environment variables
├── broken/                           ← DNS mysteries to solve (section 11)
│   ├── 01-missing-namespace.yaml
│   ├── 02-dnspolicy-default.yaml
│   └── 03-dnspolicy-none.yaml
└── scripts/
    ├── dns-check.sh                  ← A, headless, SRV, CNAME, PTR lookups in one go
    ├── coredns-edit.sh               ← safely turn on query logging, add a custom zone, restore
    └── break-dns.sh                  ← Broken #4: take DNS down on purpose (lab only!)
```

> 💡 Run every command from this folder: `cd techudaan-kubernetes/module-14-coredns-service-discovery`

> ⚠️ Labs 6, 8 and Broken #4 change CoreDNS for the **whole cluster**. Use your own kind cluster only, never a shared one.

---

## 1. The Problem: How Does an App Find Another App?

The frontend needs the catalog service. It could use:

| Option | Problem |
|---|---|
| A Pod IP | Changes every time the Pod is replaced (Day 10) |
| The Service's ClusterIP | Stable, but differs in every cluster and every environment. Hard-coding `10.96.45.12` is fragile |
| A config file with the IP | Someone must update it in every environment |
| **A name: `catalog`** | ✅ Same in every cluster. Kubernetes keeps it pointing at the right place |

Finding the address of another app at runtime is called **service discovery**. In Kubernetes, it's done with **DNS**, served by **CoreDNS**.

---

## 2. Two Ways to Discover Services

### ① Environment variables (the old way)

When a Pod starts, the kubelet injects variables for every Service that **already exists** in its namespace:

```
CATALOG_SERVICE_HOST=10.96.45.12
CATALOG_SERVICE_PORT=80
CATALOG_SERVICE_PORT_HTTP=80
```

| Pros | Cons |
|---|---|
| Works with no DNS at all | Only Services created **before** the Pod are included |
| | Never updated while the Pod runs |
| | Big namespaces → hundreds of variables in every Pod |

You'll see the ordering problem in [Lab 2](#lab-2-the-old-way-environment-variables). (You can turn them off per Pod with `enableServiceLinks: false`.)

### ② DNS (the way everyone uses)

```
http://catalog                          (same namespace)
http://catalog.day14                    (any namespace)
http://catalog.day14.svc.cluster.local  (full name, always works)
```

Names work no matter when the Service was created, and they keep working when IPs change.

---

## 3. Meet CoreDNS

CoreDNS is a small, fast DNS server (a CNCF graduated project). In Kubernetes it runs like any other app:

```
kube-system namespace
├── Deployment  coredns        (usually 2 replicas)
├── Service     kube-dns       ClusterIP 10.96.0.10   ← every Pod's nameserver
└── ConfigMap   coredns        the Corefile            ← its configuration
```

> 📛 The Service is still called `kube-dns` for history's sake: the old DNS server was named kube-dns, and many tools expect that name.

### 📒 Think of a company's reception desk with a phone book

| Reception desk | CoreDNS |
|---|---|
| "Connect me to Catalog" | A lookup for `catalog` |
| The internal phone book, updated live by HR | The `kubernetes` plugin, which watches Services and EndpointSlices through the API server |
| "That's an outside number, I'll dial out for you" | The `forward` plugin: anything not in the cluster goes to the upstream DNS |
| Remembering the last few numbers | The `cache` plugin |
| The desk's instruction sheet | The **Corefile** |

---

## 4. The Corefile, Line by Line

```bash
kubectl get configmap coredns -n kube-system -o jsonpath='{.data.Corefile}'
```

A typical one (kind and kubeadm clusters look like this):

```
.:53 {                                          ← serve every name (.) on port 53
    errors                                      ← log errors
    health {                                    ← /health on :8080 (liveness probe)
       lameduck 5s
    }
    ready                                       ← /ready on :8181 (readiness probe)
    kubernetes cluster.local in-addr.arpa ip6.arpa {   ← answer cluster names + reverse lookups
       pods insecure                            ← allow Pod A records like 10-244-1-5.ns.pod...
       fallthrough in-addr.arpa ip6.arpa        ← unknown reverse lookups go to the next plugin
       ttl 30                                   ← answers may be cached for 30s
    }
    prometheus :9153                            ← metrics for monitoring
    forward . /etc/resolv.conf {                ← everything else → the node's DNS servers
       max_concurrent 1000
    }
    cache 30                                    ← cache answers for up to 30s
    loop                                        ← detect forwarding loops and stop
    reload                                      ← re-read this file when it changes
    loadbalance                                 ← shuffle the order of multiple A records
}
```

Each line is a **plugin**. A query flows through them. The ones that matter most:

| Plugin | Job |
|---|---|
| `kubernetes` | The heart of service discovery: turns Services and Pods into DNS records |
| `forward` | Sends outside names (`github.com`) to upstream DNS |
| `cache` | Saves load and time |
| `reload` | Lets you change the Corefile without restarting CoreDNS (you'll use this in Labs 6 and 8) |
| `log` | Not on by default. Logs every query: great for learning and debugging |

---

## 5. What Records Does CoreDNS Serve?

For the `catalog` app in namespace `day14`:

| Record | Name | Answer |
|---|---|---|
| **A** (Service) | `catalog.day14.svc.cluster.local` | The ClusterIP, e.g. `10.96.45.12` |
| **A** (headless Service) | `catalog-headless.day14.svc.cluster.local` | **Every ready Pod IP** |
| **SRV** (named port) | `_http._tcp.catalog.day14.svc.cluster.local` | Port `80` + target `catalog.day14.svc.cluster.local` |
| **CNAME** (ExternalName) | `payments-gateway.day14.svc.cluster.local` | `example.com` |
| **PTR** (reverse) | `12.45.96.10.in-addr.arpa` | `catalog.day14.svc.cluster.local` |
| **A** (Pod, if `pods insecure`) | `10-244-1-5.day14.pod.cluster.local` | `10.244.1.5` |

> 💡 **SRV records** let a client discover the **port** as well as the address. Some systems (like gRPC clients, LDAP and some databases) use them. They need a **named** port in the Service.

> 💡 Headless Services plus **StatefulSets** give each Pod its own stable name, like `db-0.db.day14.svc.cluster.local`. That's how databases find each other. StatefulSets come later in the course.

---

## 6. A Pod's DNS Settings: resolv.conf and ndots

The kubelet writes this into every normal Pod:

```
search day14.svc.cluster.local svc.cluster.local cluster.local
nameserver 10.96.0.10
options ndots:5
```

| Line | Meaning |
|---|---|
| `nameserver` | Ask the `kube-dns` Service (CoreDNS) |
| `search` | Suffixes to try for short names, **in order** |
| `ndots:5` | A name with **fewer than 5 dots** is treated as short: try the search suffixes **first** |

### The hidden cost of ndots:5

Your app calls `api.github.com` (2 dots, fewer than 5). The resolver tries:

```
1. api.github.com.day14.svc.cluster.local   → NXDOMAIN ❌
2. api.github.com.svc.cluster.local         → NXDOMAIN ❌
3. api.github.com.cluster.local             → NXDOMAIN ❌
4. api.github.com                           → ✅ finally
```

Up to **4 lookups** (often doubled for IPv4 + IPv6) for every outside name. You'll **watch this happen** in [Lab 6](#lab-6-watch-every-dns-query-live).

Fixes in busy apps:

- Write outside names with a **trailing dot**: `api.github.com.` means "this is already complete"
- Lower `ndots` for that Pod with `dnsConfig` ([Lab 7](#lab-7-dnspolicy-and-dnsconfig))
- Use **NodeLocal DNSCache** (section 9)

---

## 7. dnsPolicy: 4 Options

| `dnsPolicy` | resolv.conf comes from | Cluster names work? | Use for |
|---|---|---|---|
| **ClusterFirst** (default) | Kubernetes (CoreDNS + search list) | ✅ | Almost everything |
| **Default** | The **node's** DNS settings | ❌ | Rare. ⚠️ The name is a trap: it's **not** the default ([Broken #2](#11-break-and-fix)) |
| **ClusterFirstWithHostNet** | Kubernetes, for Pods with `hostNetwork: true` | ✅ | Node agents that use the node's network |
| **None** | Only your `dnsConfig` | Only if you configure it | Full control, e.g. a custom nameserver or `ndots` |

`dnsConfig` can also be **added** to the default policy to tweak just one setting:

```yaml
spec:
  dnsConfig:
    options:
      - name: ndots
        value: "2"
```

---

## 8. Following One Lookup End to End

The frontend Pod runs `curl http://catalog`:

```
1. App asks its resolver for "catalog"
2. resolv.conf: 0 dots < 5 → try "catalog.day14.svc.cluster.local" first
3. Query goes to 10.96.0.10:53 (the kube-dns Service)
4. kube-proxy rules send it to one CoreDNS Pod (Day 13)
5. CoreDNS → kubernetes plugin → finds Service day14/catalog → answers 10.96.45.12
6. App connects to 10.96.45.12:80
7. kube-proxy rules send that to one ready catalog Pod (Day 10)
```

Every lesson from Days 10–13 shows up in one `curl`. 🎯

---

## 9. DNS in Production

| Topic | What real teams do |
|---|---|
| **CoreDNS replicas** | At least 2, spread across nodes. Many clusters scale them automatically with cluster size |
| **NodeLocal DNSCache** | A small DNS cache on **every node** (a DaemonSet). Pods ask their own node first: faster, and far fewer queries hit CoreDNS |
| **Custom domains** | Forward company names to company DNS servers, with a server block in the Corefile (you'll do this in [Lab 8](#lab-8-add-your-own-dns-names)) |
| **Monitoring** | Scrape CoreDNS metrics on `:9153`: request rate, errors, latency, cache hits |
| **NetworkPolicy** | Every egress policy must allow UDP **and** TCP port 53 to CoreDNS (Day 13, Broken #4) |
| **Managed clusters** | EKS, AKS and GKE run CoreDNS (or their own DNS) for you, often with their own way to customize it. Read your provider's docs before editing it |

> 😅 There's a famous sysadmin haiku: *"It's not DNS. There's no way it's DNS. It was DNS."* Many outages that look like "the network is down" are really DNS.

---

## 10. Hands-on Labs

### Before you start

```bash
kubectl apply -f manifests/00-namespace.yaml
kubectl config set-context --current --namespace=day14   # so you can skip -n day14
kubectl apply -f manifests/01-catalog.yaml -f manifests/02-dnsutils.yaml -f manifests/03-externalname.yaml
kubectl rollout status deployment/catalog
kubectl wait --for=condition=Ready pod/dnsutils --timeout=120s
```

---

### Lab 1: Meet CoreDNS

```bash
kubectl get deployment,pods,svc -n kube-system -l k8s-app=kube-dns
kubectl get configmap coredns -n kube-system -o jsonpath='{.data.Corefile}'
```

✅ **Expected:** a `coredns` Deployment with 2 Pods, a `kube-dns` Service (on kind, ClusterIP `10.96.0.10`), and a Corefile like the one in section 4.

Check it's the same address your Pods use:

```bash
kubectl exec dnsutils -- cat /etc/resolv.conf
```

✅ **Expected:** `nameserver` equals the `kube-dns` ClusterIP.

---

### Lab 2: The old way: environment variables

```bash
kubectl apply -f manifests/05-env-discovery.yaml
kubectl exec env-discovery -- env | grep CATALOG_ | sort
```

✅ **Expected:** `CATALOG_SERVICE_HOST`, `CATALOG_SERVICE_PORT`, `CATALOG_SERVICE_PORT_HTTP`, plus a `CATALOG_HEADLESS_...` set.

Now create a **new** Service and check again:

```bash
kubectl create service clusterip latecomer --tcp=80:80
kubectl exec env-discovery -- env | grep LATECOMER_ || echo "❌ no LATECOMER variables"
kubectl exec dnsutils -- nslookup latecomer
```

✅ **Expected:** no environment variables for `latecomer` (the Pod started before it existed), but **DNS knows it immediately**. That's why everyone uses DNS.

```bash
kubectl delete service latecomer
```

---

### Lab 3: Every kind of record

```bash
bash scripts/dns-check.sh
```

✅ **Expected:**

- **Service:** one IP (the ClusterIP)
- **Headless:** two IPs (the 2 catalog Pods)
- **SRV:** something like `0 100 80 catalog.day14.svc.cluster.local.` (priority, weight, **port**, target)
- **ExternalName:** `example.com.` plus its IPs
- **PTR:** `catalog.day14.svc.cluster.local.`

Scale and watch the headless answer change:

```bash
kubectl scale deployment catalog --replicas=4
kubectl rollout status deployment/catalog
kubectl exec dnsutils -- dig +short catalog-headless.day14.svc.cluster.local
kubectl scale deployment catalog --replicas=2
```

✅ **Expected:** 4 IPs. The normal Service still returns just **one** ClusterIP: its answer never changes.

---

### Lab 4: Short names, long names, other namespaces

```bash
kubectl exec dnsutils -- nslookup catalog
kubectl exec dnsutils -- nslookup catalog.day14
kubectl exec dnsutils -- nslookup kubernetes.default
kubectl exec dnsutils -- nslookup kubernetes
```

✅ **Expected:** the first three work. The last fails: `kubernetes` lives in `default`, and the search list starts with `day14.svc.cluster.local`, so it looks for `kubernetes.day14.svc.cluster.local`.

> 🔑 **Rule:** in the same namespace use `name`; across namespaces use at least `name.namespace`.

---

### Lab 5: Pod DNS names

```bash
IP=$(kubectl get pods -l app=catalog -o jsonpath='{.items[0].status.podIP}')
NAME=$(echo $IP | tr . -).day14.pod.cluster.local
echo $NAME
kubectl exec dnsutils -- nslookup $NAME
```

✅ **Expected:** `10-244-x-y.day14.pod.cluster.local` resolves to the Pod's IP. It works because of `pods insecure` in the Corefile. It's rarely used in apps (the Pod IP changes anyway), but now you know where it comes from.

---

### Lab 6: Watch every DNS query live

Turn on CoreDNS query logging (this saves a backup first):

```bash
bash scripts/coredns-edit.sh log-on
```

Wait 1–2 minutes for the `reload` plugin. In a **second terminal**:

```bash
kubectl logs -n kube-system -l k8s-app=kube-dns -f --max-log-requests=4
```

In the first terminal:

```bash
kubectl exec dnsutils -- nslookup catalog
kubectl exec dnsutils -- nslookup example.com
```

✅ **Expected** in the logs: for `catalog`, one `NOERROR` answer for `catalog.day14.svc.cluster.local`. For `example.com`, **three `NXDOMAIN`s first**:

```
"A IN example.com.day14.svc.cluster.local. udp ..." NXDOMAIN
"A IN example.com.svc.cluster.local. udp ..."       NXDOMAIN
"A IN example.com.cluster.local. udp ..."           NXDOMAIN
"A IN example.com. udp ..."                          NOERROR
```

That's `ndots:5` at work: 3 wasted lookups before the real one. Now with a trailing dot:

```bash
kubectl exec dnsutils -- nslookup example.com.
```

✅ **Expected:** **one** query, straight to `example.com.`.

> 💡 No internet in your lab? The upstream answer may fail, but you'll still see the 3 NXDOMAINs, which is the point.

Leave logging on for Lab 8, then restore at the end.

---

### Lab 7: dnsPolicy and dnsConfig

```bash
kubectl apply -f manifests/04-dns-policies.yaml
for P in dns-clusterfirst dns-default dns-custom; do
  echo "===== $P"; kubectl exec $P -- cat /etc/resolv.conf
done
```

✅ **Expected:**

- `dns-clusterfirst`: CoreDNS, the cluster search list, `ndots:5`
- `dns-default`: the **node's** DNS settings, no cluster search list
- `dns-custom`: exactly what's in its `dnsConfig`, with `ndots:2`

Test cluster names from each:

```bash
for P in dns-clusterfirst dns-default dns-custom; do
  printf "%-18s " $P; kubectl exec $P -- nslookup catalog.day14.svc.cluster.local >/dev/null 2>&1 && echo "✅ resolves" || echo "❌ fails"
done
```

✅ **Expected:** `dns-default` fails. It isn't asking CoreDNS at all.

> ⚠️ `dns-custom` hard-codes `10.96.0.10`. If your `kube-dns` Service has a different IP, edit the file first.

---

### Lab 8: Add your own DNS names

Companies often need names like `legacy-db.company.internal` inside the cluster. Add a small zone with the `hosts` plugin:

```bash
bash scripts/coredns-edit.sh custom-zone
bash scripts/coredns-edit.sh show | tail -10
```

Wait 1–2 minutes, then:

```bash
kubectl exec dnsutils -- nslookup shop.techudaan.internal
kubectl run web-test --rm -i --restart=Never --image=busybox:1.36 -- wget -qO- http://shop.techudaan.internal
```

✅ **Expected:** `shop.techudaan.internal` resolves to catalog's ClusterIP and the request returns `catalog from catalog-...`. You just extended the cluster's phone book. 📒

In real life, the block would usually **forward** to the company's DNS servers instead of listing names:

```
company.internal:53 {
    forward . 10.0.0.53 10.0.0.54
}
```

**Restore CoreDNS when you're done:**

```bash
bash scripts/coredns-edit.sh restore
```

---

### Clean up

```bash
bash scripts/coredns-edit.sh restore 2>/dev/null   # in case you skipped it
kubectl config set-context --current --namespace=default
kubectl delete namespace day14 day14-shop --ignore-not-found
```

---

## 11. Break and Fix

Setup:

```bash
kubectl apply -f manifests/00-namespace.yaml -f manifests/01-catalog.yaml -f manifests/02-dnsutils.yaml
```

| # | File | Symptom |
|---|---|---|
| 1 | `01-missing-namespace.yaml` | `kubectl logs caller -n day14-shop` shows `bad address` and `request failed` |
| 2 | `02-dnspolicy-default.yaml` | `kubectl exec reports -- wget -qO- -T 3 http://catalog` → `bad address` |
| 3 | `03-dnspolicy-none.yaml` | `apply` fails with an error |
| 4 | `bash scripts/break-dns.sh break` | Suddenly **every** name lookup in the cluster fails. Investigate as if you didn't know why |

<details>
<summary>💡 Solutions (try first!)</summary>

**#1 Namespace missing from the name.** `catalog.svc.cluster.local` skips the namespace part. The full form is `<service>.<namespace>.svc.cluster.local`. Change the URL to `http://catalog.day14` or `http://catalog.day14.svc.cluster.local`, then recreate the Pod.

**#2 dnsPolicy: Default.** Despite the name, `Default` is **not** the default. It gives the Pod the **node's** DNS settings, which know nothing about cluster names:

```bash
kubectl exec reports -- cat /etc/resolv.conf     # no cluster.local search, not 10.96.0.10
```

Remove the line (the real default is `ClusterFirst`) and recreate the Pod.

**#3 dnsPolicy: None without dnsConfig.** Error: you must provide `dnsConfig` when `dnsPolicy` is `None`. With `None`, Kubernetes writes nothing, so you must supply at least one nameserver. See `dns-custom` in `manifests/04-dns-policies.yaml`.

**#4 CoreDNS is down.** Work through the checklist in section 12:

```bash
kubectl exec dnsutils -- nslookup catalog                      # times out
kubectl get pods -n kube-system -l k8s-app=kube-dns            # no Pods!
kubectl get endpointslices -n kube-system -l kubernetes.io/service-name=kube-dns   # no endpoints
kubectl get deployment coredns -n kube-system                  # READY 0/0
```

Fix: `bash scripts/break-dns.sh fix`. Notice that **Pod IPs kept working the whole time**: only names failed. That's how you recognise a DNS outage.

</details>

---

## 12. DNS Debugging Checklist

"My app can't reach `catalog`." Go top to bottom:

| # | Check | Command |
|---|---|---|
| 1 | Does the **IP** work? (If yes, it's DNS. If no, it's not DNS) | `kubectl exec <pod> -- wget -qO- -T 3 http://<cluster-ip>` |
| 2 | Is the Pod using cluster DNS? | `kubectl exec <pod> -- cat /etc/resolv.conf` |
| 3 | Is the name right (namespace, spelling)? | `kubectl get svc -A \| grep <name>` |
| 4 | Does the **full** name resolve? | `kubectl exec dnsutils -- nslookup <svc>.<ns>.svc.cluster.local` |
| 5 | Are CoreDNS Pods running and ready? | `kubectl get pods -n kube-system -l k8s-app=kube-dns` |
| 6 | Does the kube-dns Service have endpoints? | `kubectl get endpointslices -n kube-system -l kubernetes.io/service-name=kube-dns` |
| 7 | Any errors in CoreDNS logs? | `kubectl logs -n kube-system -l k8s-app=kube-dns` |
| 8 | Is a NetworkPolicy blocking port 53? | `kubectl get networkpolicy -n <ns>` (Day 13) |
| 9 | Do **outside** names fail but cluster names work? | Upstream problem: check `forward` in the Corefile and the node's DNS |

---

## 13. Commands Cheat Sheet

| Task | Command |
|---|---|
| CoreDNS Pods and Service | `kubectl get pods,svc -n kube-system -l k8s-app=kube-dns` |
| Read the Corefile | `kubectl get cm coredns -n kube-system -o jsonpath='{.data.Corefile}'` |
| CoreDNS logs | `kubectl logs -n kube-system -l k8s-app=kube-dns` |
| A Pod's DNS config | `kubectl exec <pod> -- cat /etc/resolv.conf` |
| Lookup | `kubectl exec dnsutils -- nslookup <name>` |
| Short answer | `kubectl exec dnsutils -- dig +short <name>` |
| SRV record | `kubectl exec dnsutils -- dig +short SRV _<port>._tcp.<svc>.<ns>.svc.cluster.local` |
| Reverse lookup | `kubectl exec dnsutils -- dig +short -x <ip>` |
| Service env vars | `kubectl exec <pod> -- env \| grep _SERVICE_` |
| Quick DNS toolbox | `kubectl run dnsutils --image=registry.k8s.io/e2e-test-images/jessie-dnsutils:1.3 --restart=Never -- sleep infinity` |
| Restart CoreDNS | `kubectl rollout restart deployment coredns -n kube-system` |

---

## 14. Quiz and Interview Questions

### Self-check quiz

1. What is service discovery, and what are the two ways Kubernetes provides it?
2. Why don't environment variables work for a Service created after the Pod?
3. Where does CoreDNS's configuration live?
4. What does `ndots:5` do to a lookup for `api.github.com`?
5. What does a headless Service return from DNS, compared with a normal Service?
6. What does `dnsPolicy: Default` actually mean?
7. Which Corefile plugin sends outside names to upstream DNS? Which lets you edit the Corefile without a restart?
8. Pod IPs work, names don't. What's broken, and what do you check first?

<details>
<summary>Answers</summary>

1. Finding another app's address at runtime. Kubernetes offers environment variables (`<SVC>_SERVICE_HOST`) and DNS (CoreDNS).
2. They're written once, when the container starts. Only Services that already existed are included.
3. The `coredns` ConfigMap in `kube-system`, key `Corefile`.
4. It has fewer than 5 dots, so the search domains are tried first: up to 3 failed lookups before the real one.
5. A headless Service returns every ready Pod IP; a normal one returns one ClusterIP.
6. Use the node's DNS settings. Cluster names don't resolve. The real default is `ClusterFirst`.
7. `forward`; `reload`.
8. DNS. Check the Pod's `resolv.conf`, then that CoreDNS Pods are running and the `kube-dns` Service has endpoints.

</details>

### 🎤 Interview questions

- How does service discovery work in Kubernetes? Walk me through what happens when a Pod calls `http://backend`.
- What is CoreDNS? Where does it run and how is it configured?
- Explain `ndots:5`. When does it hurt performance, and how would you fix it?
- What's the difference between a ClusterIP Service and a headless Service from a DNS point of view? When do you need headless?
- How would you make names in your company's internal DNS resolvable from Pods?
- What is NodeLocal DNSCache and why would you use it?
- All name lookups in the cluster are failing. How do you troubleshoot it?

---

➡️ **Next:** Day 15: Volumes and persistent storage: keeping data when Pods die.
