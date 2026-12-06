#!/usr/bin/env bash
# TechUdaan - Day 21: remove the node labels the labs added, and uncordon everything.
for N in $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}'); do
  kubectl label node "$N" hardware- >/dev/null 2>&1
  kubectl uncordon "$N" >/dev/null 2>&1
done
kubectl get nodes -L hardware
