#!/usr/bin/env bash
# TechUdaan - Day 15: create a self-signed TLS certificate and store it as a Secret.
# Real sites use certificates from a CA (often automated with cert-manager + Let's Encrypt).
#
# Usage:  bash scripts/make-cert.sh [host] [secret-name]
#         default: secure.techudaan.local  secure-techudaan-tls  (namespace day15)

HOST="${1:-secure.techudaan.local}"
SECRET="${2:-secure-techudaan-tls}"
NS="day15"
DIR=$(mktemp -d)

openssl req -x509 -nodes -newkey rsa:2048 -days 365 \
  -keyout "$DIR/tls.key" -out "$DIR/tls.crt" \
  -subj "/CN=$HOST/O=TechUdaan Lab" \
  -addext "subjectAltName=DNS:$HOST" 2>/dev/null \
  || { echo "openssl failed (needs OpenSSL 1.1.1+ for -addext)"; exit 1; }

kubectl create secret tls "$SECRET" -n "$NS" \
  --cert="$DIR/tls.crt" --key="$DIR/tls.key" \
  --dry-run=client -o yaml | kubectl apply -f -
rm -rf "$DIR"
echo "✅ Secret $SECRET created for $HOST in namespace $NS"
kubectl get secret "$SECRET" -n "$NS"
