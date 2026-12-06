#!/usr/bin/env bash
# TechUdaan - Day 20: live view of a StatefulSet: Pods (in ordinal order), their
# IPs and nodes, and the PVC each one owns.
# Usage:  bash scripts/sts-watch.sh [statefulset]      (default: web)    Ctrl+C to stop
STS="${1:-web}"; NS="${NS:-day20}"
while true; do
  clear
  echo "TechUdaan Day 20 | statefulset: $STS | $(date +%T)"
  echo "==========================================================="
  kubectl get statefulset "$STS" -n "$NS" 2>/dev/null || echo "(not found)"
  echo; echo "PODS (name = identity)"
  kubectl get pods -n "$NS" -l "app=$STS" --sort-by=.metadata.name \
    -o custom-columns='POD:.metadata.name,READY:.status.containerStatuses[0].ready,STATUS:.status.phase,IP:.status.podIP,NODE:.spec.nodeName,CLAIM:.spec.volumes[0].persistentVolumeClaim.claimName' 2>/dev/null
  echo; echo "PVCs (kept even when Pods are deleted or scaled away)"
  kubectl get pvc -n "$NS" --sort-by=.metadata.name 2>/dev/null | grep -E "NAME|-$STS-" || echo "  (none)"
  sleep 2
done
