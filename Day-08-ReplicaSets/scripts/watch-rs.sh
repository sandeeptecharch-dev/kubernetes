#!/usr/bin/env bash
# TechUdaan - Day 8: a live view of a ReplicaSet and its Pods.
# Run it in a SECOND terminal while you do the labs in the first one.
#
# Usage:
#   bash scripts/watch-rs.sh            # watches app=web in namespace day8
#   bash scripts/watch-rs.sh api        # watches app=api
#
# Press Ctrl+C to stop.

APP="${1:-web}"
NS="${NS:-day8}"
INTERVAL="${INTERVAL:-2}"

if ! kubectl get --raw='/readyz' >/dev/null 2>&1; then
  echo "Can't reach a cluster. Start one first, e.g.: kind create cluster --name techudaan"
  exit 1
fi

while true; do
  clear
  echo "TechUdaan Day 8 | namespace: $NS | label: app=$APP | $(date +%H:%M:%S)"
  echo "================================================================"
  echo
  echo "REPLICASETS"
  kubectl get rs -n "$NS" 2>/dev/null || echo "  (none)"
  echo
  echo "PODS WITH app=$APP   (OWNER = who controls the Pod; <none> = orphan)"
  kubectl get pods -n "$NS" -l "app=$APP" \
    -o custom-columns='NAME:.metadata.name,STATUS:.status.phase,OWNER:.metadata.ownerReferences[0].name,NODE:.spec.nodeName' \
    2>/dev/null || echo "  (none)"
  echo
  echo "LATEST EVENTS"
  kubectl get events -n "$NS" --sort-by=.lastTimestamp 2>/dev/null | tail -6
  sleep "$INTERVAL"
done
