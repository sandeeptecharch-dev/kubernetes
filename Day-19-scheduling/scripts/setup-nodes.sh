#!/usr/bin/env bash
# TechUdaan - Day 19: give the worker nodes zones and disk types, like a real cloud.
#   worker 1 : zone-a, disktype=ssd
#   worker 2 : zone-a, disktype=hdd
#   worker 3 : zone-b, disktype=ssd   (Lab 5 turns this one into the "GPU node")
# Works with 2 workers too (worker 3's labels are skipped).
WORKERS=$(kubectl get nodes -l '!node-role.kubernetes.io/control-plane' -o jsonpath='{.items[*].metadata.name}' | tr ' ' '\n' | sort)
set -- $WORKERS
[ -n "$1" ] || { echo "No worker nodes found."; exit 1; }
label() { kubectl label node "$1" "topology.kubernetes.io/zone=$2" "disktype=$3" --overwrite >/dev/null && echo "  $1 → zone=$2 disktype=$3"; }
echo "Labelling workers:"
label "$1" zone-a ssd
[ -n "$2" ] && label "$2" zone-a hdd
[ -n "$3" ] && label "$3" zone-b ssd
echo
kubectl get nodes -L topology.kubernetes.io/zone,disktype,gpu
