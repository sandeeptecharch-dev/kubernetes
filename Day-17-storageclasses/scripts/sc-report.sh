#!/usr/bin/env bash
# TechUdaan - Day 17: one table with every StorageClass, its settings,
# whether it's the default, and how many PVs use it.
# Usage:  bash scripts/sc-report.sh

printf "%-22s %-8s %-24s %-8s %-21s %-7s %s\n" CLASS DEFAULT PROVISIONER RECLAIM BINDING EXPAND PVs
for SC in $(kubectl get storageclass -o jsonpath='{.items[*].metadata.name}'); do
  J=$(kubectl get storageclass "$SC" -o jsonpath='{.metadata.annotations.storageclass\.kubernetes\.io/is-default-class}|{.provisioner}|{.reclaimPolicy}|{.volumeBindingMode}|{.allowVolumeExpansion}')
  IFS='|' read -r DEF PROV REC BIND EXP <<< "$J"
  [ "$DEF" = "true" ] && DEF="⭐ yes" || DEF="-"
  [ "$EXP" = "true" ] && EXP="yes" || EXP="no"
  N=$(kubectl get pv -o jsonpath="{range .items[?(@.spec.storageClassName==\"$SC\")]}x{end}" | wc -c | tr -d ' ')
  printf "%-22s %-8s %-24s %-8s %-21s %-7s %s\n" "$SC" "$DEF" "$PROV" "${REC:-Delete}" "${BIND:-Immediate}" "$EXP" "$N"
done
echo
DEFAULTS=$(kubectl get storageclass -o jsonpath='{range .items[?(@.metadata.annotations.storageclass\.kubernetes\.io/is-default-class=="true")]}{.metadata.name}{" "}{end}')
COUNT=$(echo "$DEFAULTS" | wc -w | tr -d ' ')
case "$COUNT" in
  0) echo "⚠️  No default class: PVCs without storageClassName will wait." ;;
  1) echo "✅ Default class: $DEFAULTS" ;;
  *) echo "⚠️  $COUNT default classes ($DEFAULTS). Kubernetes uses the NEWEST one. Keep exactly one." ;;
esac
