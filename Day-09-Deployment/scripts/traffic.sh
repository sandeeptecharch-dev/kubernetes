#!/usr/bin/env bash
# TechUdaan - Day 9: send a request to the "web" Service every 0.5s and print
# the HTTP code and the nginx version that answered.
# Run it in a SECOND terminal during a rollout. Any "DOWN" line = downtime.
#
# Usage:  bash scripts/traffic.sh
# Stop:   Ctrl+C (the helper Pod is removed automatically)

NS="${NS:-day9}"
if ! kubectl get svc web -n "$NS" >/dev/null 2>&1; then
  echo "Service 'web' not found in $NS. Apply manifests/01-deployment.yaml and manifests/02-service.yaml first."
  exit 1
fi

kubectl run traffic -n "$NS" --rm -i --tty --restart=Never --quiet \
  --image=curlimages/curl:8.11.1 --command -- sh -c '
while true; do
  out=$(curl -sI -m 2 http://web 2>/dev/null)
  code=$(echo "$out" | head -1 | awk "{print \$2}")
  ver=$(echo "$out" | grep -i "^server:" | tr -d "\r" | cut -d" " -f2)
  if [ -z "$code" ]; then echo "$(date +%T)  DOWN  -------------  no answer"
  else echo "$(date +%T)  $code   $ver"; fi
  sleep 0.5
done'
