#!/usr/bin/env bash
# TechUdaan - Day 22: live view of CronJobs, Jobs and their Pods.
# Usage:  bash scripts/job-watch.sh       Stop: Ctrl+C
NS="${NS:-day22}"
while true; do
  clear
  echo "TechUdaan Day 22 | namespace: $NS | $(date +%T)"
  echo "================================================================"
  echo; echo "CRONJOBS  (schedules)"
  kubectl get cronjobs -n "$NS" 2>/dev/null || echo "  (none)"
  echo; echo "JOBS  (one per run)"
  kubectl get jobs -n "$NS" -o custom-columns='JOB:.metadata.name,COMPLETIONS:.status.succeeded,FAILED:.status.failed,ACTIVE:.status.active,STATUS:.status.conditions[-1:].type,REASON:.status.conditions[-1:].reason' 2>/dev/null
  echo; echo "PODS"
  kubectl get pods -n "$NS" --sort-by=.metadata.creationTimestamp \
    -o custom-columns='POD:.metadata.name,STATUS:.status.phase,RESTARTS:.status.containerStatuses[0].restartCount,JOB:.metadata.labels.job-name' 2>/dev/null | tail -15
  sleep 3
done
