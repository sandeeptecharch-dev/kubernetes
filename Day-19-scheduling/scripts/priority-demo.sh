#!/usr/bin/env bash
# TechUdaan - Day 19 (Lab 8): watch a high-priority Pod PREEMPT low-priority ones.
# Fills ONE worker with low-priority Pods (each requests ~40% of its memory),
# then starts a high-priority Pod that needs room on that same node.
set -e
NS="day19"
NODE=$(kubectl get nodes -l '!node-role.kubernetes.io/control-plane' -o jsonpath='{.items[0].metadata.name}')
ALLOC_KI=$(kubectl get node "$NODE" -o jsonpath='{.status.allocatable.memory}' | sed 's/Ki$//')
CHUNK_MI=$(( ALLOC_KI * 40 / 100 / 1024 ))
echo "Node: $NODE   allocatable memory: $(( ALLOC_KI / 1024 ))Mi   each Pod requests: ${CHUNK_MI}Mi (40%)"
kubectl apply -f manifests/08-priorityclasses.yaml >/dev/null

cat <<YAML | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata: { name: batch-low, namespace: $NS }
spec:
  replicas: 2
  selector: { matchLabels: { app: batch-low } }
  template:
    metadata: { labels: { app: batch-low } }
    spec:
      priorityClassName: techudaan-low
      nodeSelector: { kubernetes.io/hostname: $NODE }
      containers:
        - name: app
          image: registry.k8s.io/pause:3.10
          resources: { requests: { memory: ${CHUNK_MI}Mi } }
YAML
kubectl rollout status deployment/batch-low -n "$NS" --timeout=90s
echo; echo "Node is now ~80% requested by 2 low-priority Pods:"
kubectl get pods -n "$NS" -l app=batch-low -o wide
read -r -p $'\nPress Enter to start a HIGH-priority Pod on the same node...'

cat <<YAML | kubectl apply -f -
apiVersion: v1
kind: Pod
metadata: { name: checkout-critical, namespace: $NS }
spec:
  priorityClassName: techudaan-high
  nodeSelector: { kubernetes.io/hostname: $NODE }
  containers:
    - name: app
      image: registry.k8s.io/pause:3.10
      resources: { requests: { memory: ${CHUNK_MI}Mi } }
YAML
sleep 10
echo; kubectl get pods -n "$NS" -l 'app in (batch-low)' -o wide
kubectl get pod checkout-critical -n "$NS" -o wide
echo; echo "Events:"
kubectl get events -n "$NS" --sort-by=.lastTimestamp | grep -iE "preempt|FailedScheduling" | tail -5
