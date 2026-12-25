#!/usr/bin/env bash
# G-4: bring a FRESH kind cluster up from Git.   usage: ./bootstrap-cluster.sh
#
# The root is ONE object, bootstrap/appset.yaml: ApplicationSet "cluster-bootstrap"
# (List generator). Argo CD turns its 3 list elements into 3 Applications:
#   ingress-nginx      Helm chart 4.15.1   values: addons/ingress-nginx/values.yaml
#   metrics-server     Helm chart 3.12.2   values: addons/metrics-server/values.yaml
#   employee-mgmt-dev  helm/employee-mgmt  (app repo)   values: envs/dev/values.yaml
#
# Steps (each one is skipped / harmless if it is already done):
#   0. kind cluster $CLUSTER with its own kubeconfig + the local app images
#   1. Argo CD $ARGOCD_VERSION (server-side apply) with server.insecure=true
#   2. namespace employee-mgmt-dev + Secret db-credentials (random, never in Git)
#   3. kubectl apply -f bootstrap/appset.yaml      <- the only GitOps object applied by hand
#   4. wait until all 3 generated Applications are Synced + Healthy
#   5. Argo CD UI Ingress (needs the ingress-nginx that step 3 just installed)
#
# Needs the app repo next to this one (APP_REPO): kind config, scripts/, argocd/.
# ~/.kube/config is never read or changed: everything uses $APP_REPO/.kube/$CLUSTER.kubeconfig.
set -euo pipefail
cd "$(dirname "$0")"
APP_REPO="$(cd "${APP_REPO:-../employee-management}" && pwd)"
export CLUSTER="${CLUSTER:-emp-g4}"
export KUBECONFIG="$APP_REPO/.kube/$CLUSTER.kubeconfig"
ARGOCD_VERSION="${ARGOCD_VERSION:-v3.6.7}"
APP_TAG="${APP_TAG:-1.0.0}"
APPS="ingress-nginx metrics-server employee-mgmt-dev"
START=$(date +%s)
ts()   { date -u +%H:%M:%SZ; }
step() { echo; echo "=== [$(ts)] $*"; }

step "0. kind cluster $CLUSTER  (kubeconfig: ${KUBECONFIG#$APP_REPO/})"
if kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  echo "cluster exists - reusing it"
else
  sed "s/^name: .*/name: $CLUSTER/" "$APP_REPO/k8s/kind/kind-config.yaml" > "/tmp/kind-$CLUSTER.yaml"
  kind create cluster --config "/tmp/kind-$CLUSTER.yaml" --kubeconfig "$KUBECONFIG"
fi
kubectl wait --for=condition=Ready nodes --all --timeout=180s
for img in "employee-backend:$APP_TAG" "employee-frontend:$APP_TAG"; do
  missing=0
  for node in $(kind get nodes --name "$CLUSTER"); do
    docker exec "$node" crictl inspecti "docker.io/library/$img" >/dev/null 2>&1 || missing=1
  done
  if [ "$missing" = 0 ]; then echo "$img already on every node"
  else "$APP_REPO/scripts/load-images.sh" "$img"; fi
done

step "1. Argo CD $ARGOCD_VERSION"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
# --server-side: the ApplicationSet CRD is bigger than the 256 KB client-side apply annotation
kubectl apply -n argocd --server-side --force-conflicts \
  -f "https://raw.githubusercontent.com/argoproj/argo-cd/$ARGOCD_VERSION/manifests/install.yaml" >/dev/null
echo "install.yaml applied"
kubectl wait --for=condition=Established --timeout=60s \
  crd/applications.argoproj.io crd/applicationsets.argoproj.io
if [ "$(kubectl -n argocd get cm argocd-cmd-params-cm -o jsonpath='{.data.server\.insecure}')" != "true" ]; then
  # plain HTTP behind ingress-nginx (same as G-2)
  kubectl -n argocd patch configmap argocd-cmd-params-cm --type merge -p '{"data":{"server.insecure":"true"}}'
  kubectl -n argocd rollout restart deployment argocd-server
fi
for d in argocd-server argocd-repo-server argocd-applicationset-controller argocd-redis; do
  kubectl -n argocd rollout status "deployment/$d" --timeout=300s
done
kubectl -n argocd rollout status statefulset/argocd-application-controller --timeout=300s

step "2. namespace employee-mgmt-dev + Secret db-credentials"
kubectl create namespace employee-mgmt-dev --dry-run=client -o yaml | kubectl apply -f -
NS=employee-mgmt-dev "$APP_REPO/scripts/create-secret.sh"

step "3. ROOT: kubectl apply -f bootstrap/appset.yaml"
kubectl apply -f bootstrap/appset.yaml
ROOT_APPLIED=$(date +%s)

step "4. waiting for the generated Applications to be Synced + Healthy"
deadline=$(( $(date +%s) + 900 ))
while :; do
  line="" ; ok=1
  for app in $APPS; do
    s=$(kubectl -n argocd get application "$app" \
          -o jsonpath='{.status.sync.status}/{.status.health.status}' 2>/dev/null || true)
    line="$line  $app=${s:-<not generated yet>}"
    [ "$s" = "Synced/Healthy" ] || ok=0
  done
  echo "[$(ts)]$line"
  [ "$ok" = 1 ] && break
  [ "$(date +%s)" -lt "$deadline" ] || { echo "TIMEOUT after 15 min"; exit 1; }
  sleep 10
done

step "5. Argo CD UI Ingress -> http://argocd.localtest.me:8080"
kubectl apply -f "$APP_REPO/argocd/argocd-ingress.yaml"

step "result"
kubectl -n argocd get applicationset,applications
END=$(date +%s)
echo
echo "root applied -> all 3 Applications Synced + Healthy: $(( END - ROOT_APPLIED )) s"
echo "whole script (incl. Argo CD install):                $(( END - START )) s"
echo "UI:  http://emp.dev.localtest.me:8080    API: http://api.emp.dev.localtest.me:8080/api/employees"
echo "Argo CD: http://argocd.localtest.me:8080 (user admin; first password is in Secret argocd-initial-admin-secret)"
