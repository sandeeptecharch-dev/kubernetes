#!/usr/bin/env bash
# TechUdaan - Day 10: send N requests to a Service from INSIDE the cluster and
# count which Pod answered each one. Shows the Service spreading traffic.
#
# Usage:
#   bash scripts/lb-test.sh                  # 30 requests to http://backend
#   bash scripts/lb-test.sh 50 backend-nodeport
# Needs the client Pod: kubectl apply -f manifests/07-client.yaml

N="${1:-30}"
SVC="${2:-backend}"
NS="${NS:-day10}"

if ! kubectl get pod client -n "$NS" >/dev/null 2>&1; then
  echo "Client Pod not found. Run: kubectl apply -f manifests/07-client.yaml"
  exit 1
fi

echo "Sending $N requests to http://$SVC ..."
kubectl exec client -n "$NS" -- sh -c "
  i=0
  while [ \$i -lt $N ]; do
    curl -s -m 2 http://$SVC || echo 'FAILED'
    i=\$((i+1))
  done" | sort | uniq -c | sort -rn

echo
echo "Each line = one Pod and how many requests it served."
