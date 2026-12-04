#!/usr/bin/env bash
# TechUdaan - Day 13: connectivity matrix.
# From each client Pod, try every whoami Pod IP and the whoami Service.
# Prints OK or BLOCKED. Run it before and after applying NetworkPolicies.
#
# Usage:  bash scripts/conn-test.sh

NS="day13"
TARGETS=$(kubectl get pods -n "$NS" -l app=whoami -o jsonpath='{range .items[*]}{.status.podIP}{"\n"}{end}')
if [ -z "$TARGETS" ]; then echo "No whoami Pods. Apply manifests/02-whoami-daemonset.yaml"; exit 1; fi

printf "%-10s %-28s %s\n" "FROM" "TO" "RESULT"
printf "%-10s %-28s %s\n" "----" "--" "------"
for FROM in client stranger; do
  if ! kubectl get pod "$FROM" -n "$NS" >/dev/null 2>&1; then
    echo "$FROM Pod missing. Apply manifests/03-clients.yaml"; continue
  fi
  for T in $TARGETS whoami.day13.svc.cluster.local; do
    if kubectl exec -n "$NS" "$FROM" -- wget -q -T 3 -O /dev/null "http://$T" >/dev/null 2>&1; then
      R="✅ OK"
    else
      R="❌ BLOCKED / FAILED"
    fi
    printf "%-10s %-28s %s\n" "$FROM" "$T" "$R"
  done
done
