#!/usr/bin/env bash
# TechUdaan - Day 14: run every kind of DNS lookup from the dnsutils Pod.
# Usage:  bash scripts/dns-check.sh
# Needs:  manifests/01-catalog.yaml, 02-dnsutils.yaml, 03-externalname.yaml applied.

NS="day14"
if ! kubectl get pod dnsutils -n "$NS" >/dev/null 2>&1; then
  echo "dnsutils Pod not found. Run: kubectl apply -f manifests/02-dnsutils.yaml"; exit 1
fi
q() {  # q "title" dig-args...
  echo "▶ $1"
  shift
  kubectl exec -n "$NS" dnsutils -- dig +short "$@" 2>/dev/null | sed 's/^/    /'
  echo
}
q "Service (A record): one stable ClusterIP"         catalog.day14.svc.cluster.local
q "Headless Service: one A record per ready Pod"     catalog-headless.day14.svc.cluster.local
q "SRV record: port + target for the named port"    SRV _http._tcp.catalog.day14.svc.cluster.local
q "ExternalName: a CNAME to an outside name"         payments-gateway.day14.svc.cluster.local
CIP=$(kubectl get svc catalog -n "$NS" -o jsonpath='{.spec.clusterIP}')
q "Reverse lookup (PTR) of the ClusterIP $CIP"       -x "$CIP"
q "The API server's own Service"                     kubernetes.default.svc.cluster.local
q "An outside name (forwarded upstream by CoreDNS)"  example.com
echo "Empty answer for example.com? Your cluster may have no internet access. That's fine."
