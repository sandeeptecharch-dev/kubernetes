#!/usr/bin/env bash
# TechUdaan - Day 17: make ONE StorageClass the default (and un-default all others).
# Usage:  bash scripts/set-default-class.sh <class-name>
#         bash scripts/set-default-class.sh standard      # kind's original default
NEW="${1:?Usage: bash scripts/set-default-class.sh <class-name>}"
kubectl get storageclass "$NEW" >/dev/null || exit 1
KEY='storageclass.kubernetes.io/is-default-class'
for SC in $(kubectl get storageclass -o jsonpath='{.items[*].metadata.name}'); do
  if [ "$SC" = "$NEW" ]; then
    kubectl annotate storageclass "$SC" "$KEY=true" --overwrite >/dev/null
  else
    kubectl annotate storageclass "$SC" "$KEY=false" --overwrite >/dev/null
  fi
done
kubectl get storageclass
