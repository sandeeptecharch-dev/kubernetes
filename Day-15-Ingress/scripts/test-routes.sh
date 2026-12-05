#!/usr/bin/env bash
# TechUdaan - Day 15: send requests through the Ingress controller and show
# which app answered. No /etc/hosts editing needed: curl --resolve points each
# made-up host name at 127.0.0.1 (your kind cluster's port mapping).
#
# Usage:  bash scripts/test-routes.sh

HTTP=8080; HTTPS=8443
req() {  # req host path [https]
  local host=$1 path=$2 port=$HTTP scheme=http
  [ "$3" = "https" ] && { port=$HTTPS; scheme=https; }
  local out code
  out=$(curl -sk -m 5 -w '\n%{http_code}' --resolve "$host:$port:127.0.0.1" "$scheme://$host:$port$path")
  code=$(echo "$out" | tail -1); out=$(echo "$out" | head -1)
  printf "%-5s %-26s %-14s → %s  %s\n" "$scheme" "$host" "$path" "$code" "$out"
}
echo "SCHEME HOST                       PATH             CODE BODY"
req shop.techudaan.local   /
req blog.techudaan.local   /
req app.techudaan.local    /
req app.techudaan.local    /api
req app.techudaan.local    /api/orders
req app.techudaan.local    /apix
req random.techudaan.local /
req secure.techudaan.local / https
echo
echo "404 + 'page not found' = no Ingress rule matched (Traefik's own 404)."
