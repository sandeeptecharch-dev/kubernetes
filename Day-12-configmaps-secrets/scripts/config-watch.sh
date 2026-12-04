#!/usr/bin/env bash
# TechUdaan - Day 12: watch what ONE web Pod sees, every 5 seconds:
#   - the APP_COLOR environment variable (set at start, never changes)
#   - the theme line from index.html (a mounted file, updates by itself)
# Edit the ConfigMaps in another terminal and watch the difference.
#
# Usage:  bash scripts/config-watch.sh      Stop: Ctrl+C

NS="${NS:-day12}"
while true; do
  POD=$(kubectl get pods -n "$NS" -l app=web -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
  if [ -z "$POD" ]; then echo "No web Pod. Apply manifests/04-web-deployment.yaml"; sleep 5; continue; fi
  ENV=$(kubectl exec -n "$NS" "$POD" -- printenv APP_COLOR 2>/dev/null)
  FILE=$(kubectl exec -n "$NS" "$POD" -- grep -o 'Theme: [A-Z]*' /usr/share/nginx/html/index.html 2>/dev/null)
  printf "%s  pod=%-28s env APP_COLOR=%-8s file %s\n" "$(date +%T)" "$POD" "$ENV" "$FILE"
  sleep 5
done
