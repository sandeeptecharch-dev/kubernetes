#!/usr/bin/env bash
# TechUdaan - Day 16: follow a PVC all the way to the folder on the node (kind only).
# PVC -> PV -> node -> path on disk -> files.
#
# Usage:  bash scripts/where-is-my-data.sh <pvc-name>      (namespace day16)
PVC="${1:?Usage: bash scripts/where-is-my-data.sh <pvc-name>}"
NS="${NS:-day16}"

PV=$(kubectl get pvc "$PVC" -n "$NS" -o jsonpath='{.spec.volumeName}')
[ -n "$PV" ] || { echo "PVC $PVC is not bound yet (Pending?). Is a Pod using it?"; exit 1; }
DIR=$(kubectl get pv "$PV" -o jsonpath='{.spec.local.path}{.spec.hostPath.path}')
NODE=$(kubectl get pv "$PV" -o jsonpath='{.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions[0].values[0]}')
KEY=$(kubectl get pv "$PV" -o jsonpath='{.spec.nodeAffinity.required.nodeSelectorTerms[0].matchExpressions[0].key}')
if [ "$KEY" != "kubernetes.io/hostname" ]; then
  NODE=$(kubectl get nodes -l "$KEY=$NODE" -o jsonpath='{.items[0].metadata.name}')
fi

echo "PVC   : $NS/$PVC"
echo "PV    : $PV"
echo "Node  : $NODE"
echo "Path  : $DIR"
echo
echo "Files on the node (docker exec $NODE ls -la $DIR):"
docker exec "$NODE" ls -la "$DIR" 2>/dev/null || echo "  (couldn't look inside: not a kind cluster, or docker not available)"
