#!/usr/bin/env bash
# TechUdaan - Day 21: a node × DaemonSet grid. For each node, which DaemonSet Pods run there?
# Usage:  bash scripts/ds-map.sh [namespace]      (default: day21; use kube-system for system agents)
NS="${1:-day21}"
DSS=$(kubectl get ds -n "$NS" -o jsonpath='{.items[*].metadata.name}')
[ -n "$DSS" ] || { echo "No DaemonSets in $NS."; exit 0; }
printf "%-30s" "NODE"; for D in $DSS; do printf "%-16s" "$D"; done; echo
for N in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
  printf "%-30s" "$N"
  for D in $DSS; do
    SEL=$(kubectl get ds "$D" -n "$NS" -o jsonpath='{.spec.selector.matchLabels}' | tr -d '{}"' | tr ':' '=')
    P=$(kubectl get pods -n "$NS" -l "$SEL" --field-selector spec.nodeName="$N" -o jsonpath='{.items[0].status.phase}' 2>/dev/null)
    case "$P" in Running) M="✅";; "") M="·";; *) M="⏳ $P";; esac
    printf "%-16s" "$M"
  done; echo
done
echo; kubectl get ds -n "$NS"
