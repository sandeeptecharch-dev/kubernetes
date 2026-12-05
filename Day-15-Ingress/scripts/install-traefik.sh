#!/usr/bin/env bash
# TechUdaan - Day 15: install the Traefik Ingress controller with Helm.
#
# Why Traefik? The famous community "ingress-nginx" controller was RETIRED in
# March 2026 (no more fixes or security patches). Traefik is actively maintained,
# supports the standard Ingress API (and Gateway API), and is simple to run on kind.
#
# On kind it listens on NodePorts 30080 (HTTP) and 30443 (HTTPS), which
# kind-configs/kind-ingress.yaml maps to localhost:8080 and localhost:8443.
#
# Usage:  bash scripts/install-traefik.sh
# Needs:  helm (https://helm.sh/docs/intro/install/)

set -e
command -v helm >/dev/null || { echo "Helm not found. Install it: https://helm.sh/docs/intro/install/"; exit 1; }

helm repo add traefik https://traefik.github.io/charts >/dev/null 2>&1 || true
helm repo update traefik >/dev/null

helm upgrade --install traefik traefik/traefik \
  --namespace traefik --create-namespace \
  --set service.spec.type=NodePort \
  --set ports.web.nodePort=30080 \
  --set ports.websecure.nodePort=30443 \
  --set ingressClass.enabled=true \
  --set ingressClass.isDefaultClass=false \
  --wait

echo
kubectl get pods,svc -n traefik
echo
kubectl get ingressclass
echo
echo "✅ Traefik is ready. Test it (expect 404 until you create an Ingress):"
echo "   curl -i http://localhost:8080"
