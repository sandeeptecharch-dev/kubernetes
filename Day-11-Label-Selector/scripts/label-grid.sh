#!/usr/bin/env bash
# TechUdaan - Day 11: show every Pod with its labels as columns.
# Optional: pass a selector to filter.
#
# Usage:
#   bash scripts/label-grid.sh                         # all Pods in day11
#   bash scripts/label-grid.sh 'env=prod,tier!=data'   # only matching Pods

NS="${NS:-day11}"
SEL="${1:-}"
if [ -n "$SEL" ]; then
  echo "Selector: $SEL"
  kubectl get pods -n "$NS" -l "$SEL" -L app,env,tier,version,team --no-headers=false
  echo
  echo "Matched: $(kubectl get pods -n "$NS" -l "$SEL" --no-headers 2>/dev/null | wc -l | tr -d ' ') Pod(s)"
else
  kubectl get pods -n "$NS" -L app,env,tier,version,team
fi
