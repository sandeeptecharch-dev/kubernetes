#!/usr/bin/env bash
# TechUdaan - Day 19: which node (and zone) did each Pod land on?
# Usage:  bash scripts/where-are-my-pods.sh [label-selector]
#   e.g.  bash scripts/where-are-my-pods.sh app=checkout
NS="${NS:-day19}"
SEL="${1:-}"
ARGS=(-n "$NS" -o custom-columns='POD:.metadata.name,STATUS:.status.phase,NODE:.spec.nodeName' --no-headers)
[ -n "$SEL" ] && ARGS+=(-l "$SEL")
declare -A ZONE
for N in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
  ZONE[$N]=$(kubectl get node "$N" -o jsonpath='{.metadata.labels.topology\.kubernetes\.io/zone}')
done
printf "%-38s %-10s %-28s %s\n" POD STATUS NODE ZONE
kubectl get pods "${ARGS[@]}" | while read -r P S N; do
  printf "%-38s %-10s %-28s %s\n" "$P" "$S" "$N" "${ZONE[$N]:--}"
done
echo
echo "Pods per node:"
kubectl get pods "${ARGS[@]}" | awk '{print "  " ($3=="<none>" ? "(not scheduled)" : $3)}' | sort | uniq -c
