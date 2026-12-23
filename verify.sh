#!/usr/bin/env bash
# G-3: read-only check of all environments; saves docs/evidence/g3-apps.txt and g3-envs.txt.
# Changes nothing in the cluster.
set -uo pipefail
cd "$(dirname "$0")"
APP_REPO="${APP_REPO:-../employee-management}"
source "$APP_REPO/scripts/env.sh"
OUT=docs/evidence
mkdir -p "$OUT"
ENVS="${*:-dev stg prod}"

{
  echo "=== $(date -u +%Y-%m-%dT%H:%M:%SZ)  context: $(kubectl config current-context)"
  echo; echo "=== argocd app list"
  argocd app list
  echo; echo "=== sync policy as stored in the cluster"
  kubectl -n argocd get applications.argoproj.io -o custom-columns='APP:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status,PRUNE:.spec.syncPolicy.automated.prune,SELF-HEAL:.spec.syncPolicy.automated.selfHeal,OPTIONS:.spec.syncPolicy.syncOptions,REVISIONS:.status.sync.revisions'
  for env in $ENVS; do
    echo; echo "=== argocd app get employee-mgmt-$env"
    argocd app get "employee-mgmt-$env"
  done
} 2>&1 | tee "$OUT/g3-apps.txt"

{
  echo "=== $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  for env in $ENVS; do
    ns="employee-mgmt-$env"
    hosts=$(kubectl -n "$ns" get ingress employee-mgmt -o jsonpath='{.spec.rules[*].host}')
    app_host=${hosts%% *}; api_host=${hosts##* }
    echo; echo "################ $env  (namespace $ns)"
    kubectl -n "$ns" get pods,hpa,pdb,pvc,ingress,cronjob 2>&1
    # key NAMES only, never values
    echo "secret db-credentials keys: $(kubectl -n "$ns" get secret db-credentials -o json 2>/dev/null | python3 -c 'import sys,json; print(", ".join(sorted(json.load(sys.stdin)["data"])))' 2>/dev/null || echo MISSING)"
    kubectl -n "$ns" get deploy -o jsonpath='{range .items[*]}{.metadata.name}: image={.spec.template.spec.containers[0].image} replicas={.status.replicas}{"\n"}{end}'
    echo "GET http://$app_host:8080/            -> $(curl -s -o /dev/null -w '%{http_code}' "http://$app_host:8080/")"
    echo "GET http://$app_host:8080/api/employees -> $(curl -s -o /dev/null -w '%{http_code}' "http://$app_host:8080/api/employees")"
    echo "GET http://$api_host:8080/api/version  -> $(curl -s "http://$api_host:8080/api/version")"
  done
} 2>&1 | tee "$OUT/g3-envs.txt"
