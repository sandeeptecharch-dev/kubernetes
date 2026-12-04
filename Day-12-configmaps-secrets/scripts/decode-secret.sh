#!/usr/bin/env bash
# TechUdaan - Day 12: decode every key of a Secret.
# The point: base64 is NOT security. Anyone with read access to a Secret
# can do exactly this. Protect Secrets with RBAC and encryption at rest.
#
# Usage:  bash scripts/decode-secret.sh [secret-name] [namespace]
#         (default: db-credentials in day12)

NAME="${1:-db-credentials}"
NS="${2:-day12}"
if ! kubectl get secret "$NAME" -n "$NS" >/dev/null 2>&1; then
  echo "Secret $NAME not found in $NS. Apply manifests/05-secret.yaml first."
  exit 1
fi

echo "Secret: $NAME (namespace $NS)"
echo "-----------------------------------------------"
for KEY in $(kubectl get secret "$NAME" -n "$NS" -o go-template='{{range $k, $v := .data}}{{$k}}{{"\n"}}{{end}}'); do
  ENC=$(kubectl get secret "$NAME" -n "$NS" -o jsonpath="{.data.$KEY}")
  DEC=$(echo "$ENC" | base64 -d)
  printf "%-14s stored: %-40s decoded: %s\n" "$KEY" "$ENC" "$DEC"
done
echo
echo "😬 That took one command. base64 is encoding, not encryption."
