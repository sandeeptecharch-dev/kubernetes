#!/usr/bin/env bash
# TechUdaan - Day 23: live view of Pods and the state of each init container.
# Usage:  bash scripts/init-watch.sh [namespace]      (default: day23)    Ctrl+C to stop
NS="${1:-day23}"
while true; do
  clear
  echo "TechUdaan Day 23 | namespace: $NS | $(date +%T)"
  echo "======================================================================"
  kubectl get pods -n "$NS" 2>/dev/null
  echo
  echo "INIT CONTAINERS  (name: state)"
  for P in $(kubectl get pods -n "$NS" -o jsonpath='{.items[*].metadata.name}' 2>/dev/null); do
    S=$(kubectl get pod "$P" -n "$NS" -o jsonpath='{range .status.initContainerStatuses[*]}{.name}:{.state.running.startedAt}{.state.waiting.reason}{.state.terminated.reason} {end}' 2>/dev/null)
    [ -n "$S" ] && printf "  %-34s %s\n" "$P" "$(echo "$S" | sed -E 's/:[0-9T:-]+Z/:Running/g')"
  done
  sleep 2
done
