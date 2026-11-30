#!/usr/bin/env bash
# TechUdaan - Day 7: check manifests WITHOUT creating anything.
# Uses a server-side dry run: the API server runs every check (schema,
# apiVersion, selectors...) but saves nothing.
#
# Usage:
#   bash scripts/validate.sh                 # checks manifests/ and broken/
#   bash scripts/validate.sh path/to/file.yaml [more files...]

GREEN='\033[0;32m'; RED='\033[0;31m'; NC='\033[0m'

if ! kubectl get --raw='/readyz' >/dev/null 2>&1; then
  echo "Can't reach a cluster. Start one first, e.g.:"
  echo "  kind create cluster --name techudaan"
  exit 1
fi

if [ "$#" -gt 0 ]; then FILES=("$@"); else FILES=(manifests/*.yaml broken/*.yaml); fi

PASS=0; FAIL=0
for f in "${FILES[@]}"; do
  [ -f "$f" ] || { echo "skip: $f (not a file)"; continue; }
  OUT=$(kubectl apply --dry-run=server -f "$f" 2>&1)
  if [ $? -eq 0 ]; then
    echo -e "${GREEN}[VALID]${NC}   $f"
    PASS=$((PASS+1))
  else
    echo -e "${RED}[INVALID]${NC} $f"
    echo "$OUT" | sed 's/^/          /' | head -4
    FAIL=$((FAIL+1))
  fi
done

echo
echo "Valid: $PASS   Invalid: $FAIL"
echo "Note: a VALID file can still be WRONG (see broken/05: it passes, but its Service finds no Pods)."
