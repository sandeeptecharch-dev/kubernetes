#!/usr/bin/env bash
# TechUdaan - Day 8: chaos monkey (lab version).
# Deletes one random Pod with the given label every few seconds, so you can
# watch the ReplicaSet heal the damage. Only touches namespace day8.
#
# Usage:
#   bash scripts/chaos.sh               # kill an app=web Pod every 10s, 5 rounds
#   ROUNDS=10 EVERY=5 bash scripts/chaos.sh web
#
# Run scripts/watch-rs.sh in another terminal to see the healing live.

APP="${1:-web}"
NS="day8"
ROUNDS="${ROUNDS:-5}"
EVERY="${EVERY:-10}"

for i in $(seq 1 "$ROUNDS"); do
  POD=$(kubectl get pods -n "$NS" -l "app=$APP" --field-selector=status.phase=Running \
        -o jsonpath='{.items[*].metadata.name}' | tr ' ' '\n' | shuf -n 1)
  if [ -z "$POD" ]; then
    echo "No running Pods with app=$APP in $NS. Did you apply manifests/01-replicaset.yaml?"
    exit 1
  fi
  echo "[$i/$ROUNDS] 💥 deleting $POD"
  kubectl delete pod "$POD" -n "$NS" --wait=false >/dev/null
  sleep 2
  echo "        Pods now: $(kubectl get pods -n "$NS" -l "app=$APP" --no-headers | wc -l | tr -d ' ')"
  [ "$i" -lt "$ROUNDS" ] && sleep "$EVERY"
done

echo
echo "Done. The ReplicaSet should be back to its desired count:"
kubectl get rs -n "$NS"
