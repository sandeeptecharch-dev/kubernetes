#!/usr/bin/env bash
# TechUdaan - Day 13: print a map of your cluster's network.
# Nodes (their IP and the Pod IP range they own), Pods (IP + node), Services (ClusterIP).
#
# Usage:  bash scripts/net-map.sh [namespace]     (default: day13)

NS="${1:-day13}"
echo "=== NODES: node IP and the Pod IP range (podCIDR) each node hands out ==="
kubectl get nodes -o custom-columns='NODE:.metadata.name,NODE-IP:.status.addresses[?(@.type=="InternalIP")].address,POD-CIDR:.spec.podCIDR'
echo
echo "=== PODS in $NS: every Pod has its own IP, from its node's podCIDR ==="
kubectl get pods -n "$NS" -o custom-columns='POD:.metadata.name,POD-IP:.status.podIP,NODE:.spec.nodeName' 2>/dev/null
echo
echo "=== SERVICES in $NS: virtual IPs from the Service range ==="
kubectl get svc -n "$NS" -o custom-columns='SERVICE:.metadata.name,CLUSTER-IP:.spec.clusterIP,PORTS:.spec.ports[*].port' 2>/dev/null
echo
echo "=== CLUSTER DNS ==="
kubectl get svc kube-dns -n kube-system -o custom-columns='SERVICE:.metadata.name,CLUSTER-IP:.spec.clusterIP'
echo
echo "Notice: 3 different IP ranges. Node IPs, Pod IPs (podCIDR), Service IPs (ClusterIP)."
