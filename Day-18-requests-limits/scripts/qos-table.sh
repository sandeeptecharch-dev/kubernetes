#!/usr/bin/env bash
# TechUdaan - Day 18: every Pod in a namespace with its QoS class,
# requests and limits (first container), in one table.
# Usage:  bash scripts/qos-table.sh [namespace]      (default: day18)
NS="${1:-day18}"
kubectl get pods -n "$NS" -o custom-columns='POD:.metadata.name,QOS:.status.qosClass,CPU-REQ:.spec.containers[0].resources.requests.cpu,CPU-LIM:.spec.containers[0].resources.limits.cpu,MEM-REQ:.spec.containers[0].resources.requests.memory,MEM-LIM:.spec.containers[0].resources.limits.memory,STATUS:.status.phase'
echo
echo "Under memory pressure the kubelet evicts:  BestEffort first → Burstable → Guaranteed last"
