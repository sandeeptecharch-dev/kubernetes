#!/usr/bin/env bash
# TechUdaan - Day 20: call every StatefulSet Pod by its OWN stable DNS name,
# then call the headless Service name.
# Usage:  bash scripts/dns-test.sh [statefulset] [replicas]     (default: web 3)
STS="${1:-web}"; N="${2:-3}"; NS="day20"
kubectl get pod client -n "$NS" >/dev/null 2>&1 || { echo "Apply manifests/03-client.yaml first."; exit 1; }
for i in $(seq 0 $((N-1))); do
  NAME="$STS-$i.$STS.$NS.svc.cluster.local"
  echo "▶ $NAME"
  kubectl exec -n "$NS" client -- nslookup "$NAME" 2>/dev/null | awk '/^Address/ && !/:53$/ {print "    IP: " $2}'
  kubectl exec -n "$NS" client -- wget -qO- -T 3 "http://$NAME" 2>/dev/null | sed 's/^/    /'
  echo
done
echo "▶ $STS.$NS.svc.cluster.local (the headless Service: one A record per ready Pod)"
kubectl exec -n "$NS" client -- nslookup "$STS.$NS.svc.cluster.local" 2>/dev/null | awk '/^Address/ && !/:53$/ {print "    " $2}'
