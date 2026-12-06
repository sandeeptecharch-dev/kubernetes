#!/usr/bin/env bash
# TechUdaan - Day 24: live view: Pods (READY + RESTARTS), Service endpoints, latest probe events.
# Usage:  bash scripts/probe-watch.sh [app-label]      (default: all Pods in day24)    Ctrl+C to stop
NS="${NS:-day24}"; APP="${1:-}"
SEL=(); [ -n "$APP" ] && SEL=(-l "app=$APP")
while true; do
  clear
  echo "TechUdaan Day 24 | namespace: $NS ${APP:+| app=$APP} | $(date +%T)"
  echo "======================================================================"
  kubectl get pods -n "$NS" "${SEL[@]}" -o custom-columns='POD:.metadata.name,READY:.status.containerStatuses[0].ready,RESTARTS:.status.containerStatuses[0].restartCount,STATUS:.status.phase,IP:.status.podIP' 2>/dev/null
  if [ -n "$APP" ] && kubectl get svc "$APP" -n "$NS" >/dev/null 2>&1; then
    echo; echo "SERVICE $APP → ready endpoints:"
    kubectl get endpointslices -n "$NS" -l "kubernetes.io/service-name=$APP" \
      -o jsonpath='{range .items[*].endpoints[*]}  {.addresses[0]}  ready={.conditions.ready}{"\n"}{end}'
  fi
  echo; echo "LATEST PROBE EVENTS"
  kubectl get events -n "$NS" --sort-by=.lastTimestamp 2>/dev/null | grep -E "Unhealthy|Killing|probe" | tail -5 | cut -c1-150
  sleep 2
done
