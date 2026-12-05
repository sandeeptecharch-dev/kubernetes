#!/usr/bin/env bash
# TechUdaan - Day 16: live view of StorageClasses, PVs, PVCs and the Pods using them.
# Usage:  bash scripts/storage-watch.sh       Stop: Ctrl+C
NS="${NS:-day16}"
while true; do
  clear
  echo "TechUdaan Day 16 | namespace: $NS | $(date +%T)"
  echo "================================================================"
  echo; echo "STORAGECLASSES  (how disks get made)"
  kubectl get storageclass
  echo; echo "PERSISTENTVOLUMES  (the actual disks, cluster-wide)"
  kubectl get pv -o custom-columns='NAME:.metadata.name,SIZE:.spec.capacity.storage,MODES:.spec.accessModes[*],RECLAIM:.spec.persistentVolumeReclaimPolicy,STATUS:.status.phase,CLAIM:.spec.claimRef.name,CLASS:.spec.storageClassName' 2>/dev/null
  echo; echo "PERSISTENTVOLUMECLAIMS in $NS  (requests for disk)"
  kubectl get pvc -n "$NS" 2>/dev/null
  echo; echo "PODS in $NS"
  kubectl get pods -n "$NS" -o custom-columns='POD:.metadata.name,STATUS:.status.phase,NODE:.spec.nodeName,CLAIMS:.spec.volumes[*].persistentVolumeClaim.claimName' 2>/dev/null
  sleep 3
done
