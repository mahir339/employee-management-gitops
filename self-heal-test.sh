#!/usr/bin/env bash
# G-3 proof: a manual `kubectl edit` is reverted by Argo CD self-heal.
#   ./self-heal-test.sh <env> [replicas]      e.g. ./self-heal-test.sh prod 5
# Edits the frontend Deployment's replicas (the frontend has no HPA, so only Git
# owns that field) with a real `kubectl edit`; KUBE_EDITOR=sed makes it non-interactive.
# Then polls every second until the value is back to the Git value (max 3 minutes).
set -uo pipefail
cd "$(dirname "$0")"
APP_REPO="${APP_REPO:-../employee-management}"
source "$APP_REPO/scripts/env.sh"
env="${1:?usage: $0 <dev|stg|prod> [replicas]}"
ns="employee-mgmt-$env"
want="${2:-5}"
out="docs/evidence/g3-self-heal-edit-$env.txt"
ts() { date -u +%H:%M:%SZ; }

{
  git_val=$(kubectl -n "$ns" get deploy frontend -o jsonpath='{.spec.replicas}')
  echo "$(ts) Git value: frontend spec.replicas=$git_val   (app $(argocd app get employee-mgmt-$env -o json | python3 -c 'import sys,json;s=json.load(sys.stdin)["status"];print(s["sync"]["status"],s["health"]["status"])'))"
  echo "$(ts) kubectl -n $ns edit deployment/frontend   (replicas $git_val -> $want)"
  start=$(date +%s)
  KUBE_EDITOR="sed -i -E 's/^  replicas: [0-9]+/  replicas: $want/'" kubectl -n "$ns" edit deployment/frontend
  for i in $(seq 1 180); do
    r=$(kubectl -n "$ns" get deploy frontend -o jsonpath='{.spec.replicas}')
    echo "$(ts) spec.replicas=$r"
    if [ "$r" = "$git_val" ] && [ "$i" -gt 1 ]; then
      echo "$(ts) REVERTED by Argo CD self-heal after $(( $(date +%s) - start ))s (limit: ~3 minutes)"
      break
    fi
    sleep 1
  done
  echo; echo "--- Deployment events"
  kubectl -n "$ns" get events --field-selector involvedObject.kind=Deployment,involvedObject.name=frontend --sort-by=.lastTimestamp | tail -3
  echo; echo "--- Argo CD app after the test"
  argocd app get "employee-mgmt-$env" | sed -n '/^Sync Policy/,/^Health Status/p'
} 2>&1 | tee "$out"
