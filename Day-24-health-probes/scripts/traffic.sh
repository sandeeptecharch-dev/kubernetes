#!/usr/bin/env bash
# TechUdaan - Day 24: send 20 requests to a Service and count the answers.
# Usage:  bash scripts/traffic.sh <service>      e.g.  bash scripts/traffic.sh shop-ready
SVC="${1:?Usage: bash scripts/traffic.sh <service>}"
kubectl get pod client -n day24 >/dev/null 2>&1 || { echo "Apply manifests/07-client.yaml first."; exit 1; }
kubectl exec -n day24 client -- sh -c "
  for i in \$(seq 20); do
    wget -qO- -T 2 http://$SVC 2>/dev/null || echo 'ERROR (404 or no answer)'
  done" | sort | uniq -c | sort -rn
