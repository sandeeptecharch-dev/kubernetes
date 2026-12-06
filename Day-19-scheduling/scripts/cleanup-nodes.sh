#!/usr/bin/env bash
# TechUdaan - Day 19: remove every label and taint the labs added to nodes.
for N in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
  kubectl label node "$N" topology.kubernetes.io/zone- disktype- gpu- techudaan/maintenance-target- >/dev/null 2>&1
  kubectl taint node "$N" gpu- maintenance- >/dev/null 2>&1
  kubectl uncordon "$N" >/dev/null 2>&1
done
kubectl delete priorityclass techudaan-low techudaan-high --ignore-not-found
kubectl get nodes -L topology.kubernetes.io/zone,disktype,gpu
echo "Taints left (control plane only is normal):"
kubectl get nodes -o custom-columns='NODE:.metadata.name,TAINTS:.spec.taints[*].key'
