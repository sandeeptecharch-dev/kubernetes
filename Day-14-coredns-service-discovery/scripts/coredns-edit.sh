#!/usr/bin/env bash
# TechUdaan - Day 14: safely edit CoreDNS's Corefile on a LAB cluster.
#
#   bash scripts/coredns-edit.sh show          # print the current Corefile
#   bash scripts/coredns-edit.sh log-on        # log every DNS query (Lab 6)
#   bash scripts/coredns-edit.sh custom-zone   # add techudaan.internal names (Lab 8)
#   bash scripts/coredns-edit.sh restore       # put the original Corefile back
#
# The first change saves a backup to ./coredns-backup.Corefile.
# CoreDNS's "reload" plugin picks up changes by itself, usually within 1-2 minutes.
# ⚠️ Only on your kind/lab cluster. Never experiment on a shared cluster's DNS.

set -e
BACKUP="./coredns-backup.Corefile"
CURRENT=$(mktemp)
kubectl get configmap coredns -n kube-system -o jsonpath='{.data.Corefile}' > "$CURRENT"

save_backup() { [ -f "$BACKUP" ] || { cp "$CURRENT" "$BACKUP"; echo "Backup saved: $BACKUP"; }; }
push() {
  kubectl create configmap coredns -n kube-system --from-file=Corefile="$1" \
    --dry-run=client -o yaml | kubectl replace -f -
  echo "Applied. Wait 1-2 minutes for CoreDNS to reload, then watch:"
  echo "  kubectl logs -n kube-system -l k8s-app=kube-dns -f"
}

case "$1" in
  show)
    cat "$CURRENT" ;;
  log-on)
    save_backup
    if grep -qE '^\s+log$' "$CURRENT"; then echo "Logging is already on."; exit 0; fi
    sed '0,/^\s*errors/s//    log\n    errors/' "$CURRENT" > "$CURRENT.new"
    push "$CURRENT.new" ;;
  custom-zone)
    save_backup
    IP=$(kubectl get svc catalog -n day14 -o jsonpath='{.spec.clusterIP}')
    [ -n "$IP" ] || { echo "Service catalog not found in day14. Apply manifests/01-catalog.yaml"; exit 1; }
    if grep -q "techudaan.internal" "$CURRENT"; then echo "Zone already added."; exit 0; fi
    cp "$CURRENT" "$CURRENT.new"
    cat >> "$CURRENT.new" <<ZONE
techudaan.internal:53 {
    errors
    hosts {
        $IP legacy-catalog.techudaan.internal
        $IP shop.techudaan.internal
    }
    cache 30
}
ZONE
    echo "Mapping *.techudaan.internal names to catalog's ClusterIP $IP"
    push "$CURRENT.new" ;;
  restore)
    [ -f "$BACKUP" ] || { echo "No backup found ($BACKUP). Nothing to restore."; exit 1; }
    push "$BACKUP"
    rm -f "$BACKUP"; echo "Original Corefile restored and backup removed." ;;
  *)
    sed -n '2,10p' "$0" ;;
esac
rm -f "$CURRENT" "$CURRENT.new"
