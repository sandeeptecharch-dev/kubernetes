#!/usr/bin/env bash
# TechUdaan - Day 18: install metrics-server so "kubectl top" works.
# kind's kubelets use self-signed certificates, so on kind we add
# --kubelet-insecure-tls. Never do that on a real cluster.
#
# Usage:  bash scripts/install-metrics-server.sh
set -e
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
kubectl patch deployment metrics-server -n kube-system --type=json \
  -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
kubectl rollout status deployment/metrics-server -n kube-system --timeout=180s
echo
echo "Waiting ~60s for the first metrics..."
for i in $(seq 1 12); do
  if kubectl top nodes >/dev/null 2>&1; then kubectl top nodes; exit 0; fi
  sleep 5
done
echo "No metrics yet. Try 'kubectl top nodes' again in a minute."
