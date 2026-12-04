#!/usr/bin/env bash
# TechUdaan - Day 14 BROKEN #4: "It's always DNS."
# Scales CoreDNS to 0 on your LAB cluster, so you can see what a DNS outage looks like.
#
#   bash scripts/break-dns.sh break     # take DNS down
#   bash scripts/break-dns.sh fix       # bring it back (2 replicas)
#
# ⚠️ Only on your kind/lab cluster. Every name lookup in the cluster fails while it's down.

case "$1" in
  break)
    read -r -p "Scale CoreDNS to 0 on context '$(kubectl config current-context)'? (yes/no) " A
    [ "$A" = "yes" ] || { echo "Cancelled."; exit 0; }
    kubectl scale deployment coredns -n kube-system --replicas=0
    echo "DNS is down. Now try:  kubectl exec dnsutils -n day14 -- nslookup catalog"
    echo "Then investigate as if you didn't know why. Fix with: bash scripts/break-dns.sh fix" ;;
  fix)
    kubectl scale deployment coredns -n kube-system --replicas=2
    kubectl rollout status deployment coredns -n kube-system ;;
  *)
    echo "Usage: bash scripts/break-dns.sh break|fix" ;;
esac
