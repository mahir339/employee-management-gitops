#!/usr/bin/env bash
# G-3: register environments with Argo CD.  usage: ./bootstrap.sh dev stg prod
#
# Per environment, in this order:
#   1. namespace employee-mgmt-<env>      (exists before step 2 can put a Secret in it)
#   2. Secret db-credentials              (never in Git: random passwords from create-secret.sh)
#   3. kubectl apply apps/<env>.yaml       (the only kubectl apply; from here Argo CD syncs from Git)
# Then waits until Argo CD reports the Application Synced + Healthy.
#
# Needs the app repo next to this one (APP_REPO) for scripts/env.sh + create-secret.sh,
# and the argocd CLI logged in (argocd login argocd.localtest.me:8080 --grpc-web --plaintext).
set -euo pipefail
cd "$(dirname "$0")"
APP_REPO="${APP_REPO:-../employee-management}"
[ $# -gt 0 ] || { echo "usage: $0 dev [stg] [prod]"; exit 1; }

for env in "$@"; do
  [ -f "apps/$env.yaml" ] || { echo "no apps/$env.yaml"; exit 1; }
  ns="employee-mgmt-$env"
  echo "=== $env -> namespace $ns"
  (
    export NS="$ns"
    source "$APP_REPO/scripts/env.sh"           # KUBECONFIG of the emp-week2 cluster only
    kubectl create namespace "$ns" --dry-run=client -o yaml | kubectl apply -f -
    "$APP_REPO/scripts/create-secret.sh"        # skips if the Secret already exists
    kubectl apply -f "apps/$env.yaml"
  )
done

for env in "$@"; do
  argocd app wait "employee-mgmt-$env" --sync --health --timeout 600
done
argocd app list
