#!/usr/bin/env bash
# TechUdaan - Day 10: live view of a Service, its EndpointSlices and its Pods.
# Shows exactly which Pod IPs the Service will send traffic to, and when that changes.
#
# Usage:  bash scripts/endpoints-watch.sh [service-name]     (default: backend)
# Stop:   Ctrl+C

SVC="${1:-backend}"
NS="${NS:-day10}"
while true; do
  clear
  echo "TechUdaan Day 10 | service: $SVC | namespace: $NS | $(date +%H:%M:%S)"
  echo "======================================================================"
  echo; echo "SERVICE"
  kubectl get svc "$SVC" -n "$NS" -o wide 2>/dev/null || echo "  (not found)"
  echo; echo "ENDPOINTSLICES  (the Pod IPs this Service sends traffic to)"
  kubectl get endpointslices -n "$NS" -l "kubernetes.io/service-name=$SVC" \
    -o custom-columns='NAME:.metadata.name,ADDRESSES:.endpoints[*].addresses[0],READY:.endpoints[*].conditions.ready' \
    2>/dev/null
  SEL=$(kubectl get svc "$SVC" -n "$NS" -o jsonpath='{.spec.selector}' 2>/dev/null \
        | tr -d '{}"' | tr ':' '=')
  echo; echo "PODS MATCHING THE SELECTOR  ($SEL)"
  if [ -n "$SEL" ]; then
    kubectl get pods -n "$NS" -l "$SEL" \
      -o custom-columns='NAME:.metadata.name,READY:.status.containerStatuses[0].ready,IP:.status.podIP,NODE:.spec.nodeName' \
      2>/dev/null
  else
    echo "  (no selector)"
  fi
  sleep 2
done
