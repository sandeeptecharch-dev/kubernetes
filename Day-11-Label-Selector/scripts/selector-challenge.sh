#!/usr/bin/env bash
# TechUdaan - Day 11: selector challenge. 8 questions, you type the selector.
# The script runs it and checks whether you selected exactly the right Pods.
#
# Setup:  kubectl apply -f manifests/00-namespace.yaml -f manifests/01-shop-pods.yaml
# Usage:  bash scripts/selector-challenge.sh
#
# Type a selector like:   env=prod,app=backend
# Type "skip" to see a possible answer and move on.

NS="day11"
GREEN='\033[0;32m'; RED='\033[0;31m'; YEL='\033[1;33m'; NC='\033[0m'

if ! kubectl get pod frontend-prod-1 -n "$NS" >/dev/null 2>&1; then
  echo "Playground Pods not found. Run:"
  echo "  kubectl apply -f manifests/00-namespace.yaml -f manifests/01-shop-pods.yaml"
  exit 1
fi

QUESTIONS=(
  "All production Pods"
  "All backend Pods in production"
  "Everything that is NOT a database"
  "Pods in dev OR staging"
  "Pods owned by team payments or platform, but only in prod"
  "All Pods that are not on version v1"
  "Frontend Pods except the dev one"
  "Pods that have a 'team' label at all (hint: every one does)"
)
ANSWERS=(
  "env=prod"
  "app=backend,env=prod"
  "app!=db"
  "env in (dev,staging)"
  "team in (payments,platform),env=prod"
  "version!=v1"
  "app=frontend,env!=dev"
  "team"
)

# Only the 8 playground Pods count, so Pods from other labs don't get in the way.
names() { kubectl get pods -n "$NS" -l "$1,playground=shop" -o name 2>/dev/null | sort | tr '\n' ' '; }

echo "Pods available:"
kubectl get pods -n "$NS" -L app,env,tier,version,team -l playground=shop
echo
SCORE=0
for i in "${!QUESTIONS[@]}"; do
  echo -e "${YEL}Q$((i+1)). ${QUESTIONS[$i]}${NC}"
  EXPECTED=$(names "${ANSWERS[$i]}")
  while true; do
    read -r -p "   selector> " INPUT
    if [ "$INPUT" = "skip" ]; then
      echo "   One answer: -l '${ANSWERS[$i]}'"; echo; break
    fi
    GOT=$(names "$INPUT")
    if [ -n "$GOT" ] && [ "$GOT" = "$EXPECTED" ]; then
      echo -e "   ${GREEN}✅ Correct!${NC} $(echo "$GOT" | wc -w | tr -d ' ') Pod(s)"; echo
      SCORE=$((SCORE+1)); break
    else
      echo -e "   ${RED}❌ Not quite.${NC} You selected: ${GOT:-nothing (check the syntax)}"
      echo "   Try again, or type skip."
    fi
  done
done
echo "Score: $SCORE / ${#QUESTIONS[@]}"
