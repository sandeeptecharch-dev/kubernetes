#!/usr/bin/env bash
# TechUdaan - Day 18: for each node, how much CPU/memory exists and how much
# is already PROMISED to Pods (sum of requests). The scheduler uses the second one.
# Usage:  bash scripts/node-budget.sh
for N in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
  CAP=$(kubectl get node "$N" -o jsonpath='cpu={.status.capacity.cpu} mem={.status.capacity.memory}')
  ALLOC=$(kubectl get node "$N" -o jsonpath='cpu={.status.allocatable.cpu} mem={.status.allocatable.memory}')
  echo "=== $N"
  echo "  capacity    : $CAP"
  echo "  allocatable : $ALLOC   (capacity minus what's reserved for the system)"
  kubectl describe node "$N" | sed -n '/Allocated resources:/,/Events:/p' | sed '/Events:/d' | sed 's/^/  /'
done
