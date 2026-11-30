#!/usr/bin/env bash
# TechUdaan - Day 9: live view of a Deployment, its ReplicaSets and Pods.
# Run it in another terminal while you do a rollout.
#
# Usage:  bash scripts/rollout-watch.sh [deployment-name]     (default: web)

DEP="${1:-web}"
NS="${NS:-day9}"
while true; do
  clear
  echo "TechUdaan Day 9 | deployment: $DEP | namespace: $NS | $(date +%H:%M:%S)"
  echo "======================================================================"
  echo; echo "DEPLOYMENT"
  kubectl get deploy "$DEP" -n "$NS" 2>/dev/null || echo "  (not found)"
  echo; echo "REPLICASETS  (one goes up, one goes down during a rollout)"
  kubectl get rs -n "$NS" -l "app=$DEP" \
    -o custom-columns='NAME:.metadata.name,DESIRED:.spec.replicas,READY:.status.readyReplicas,IMAGE:.spec.template.spec.containers[0].image,REVISION:.metadata.annotations.deployment\.kubernetes\.io/revision' \
    2>/dev/null
  echo; echo "PODS"
  kubectl get pods -n "$NS" -l "app=$DEP" \
    -o custom-columns='NAME:.metadata.name,READY:.status.containerStatuses[0].ready,STATUS:.status.phase,IMAGE:.spec.containers[0].image' \
    2>/dev/null
  sleep 2
done
