#!/usr/bin/env bash
# G-4 read-only check: writes docs/evidence/g4-apps.txt + g4-cluster.txt. Changes nothing.
# usage: ./verify-g4.sh        (CLUSTER=emp-g4 by default, its own kubeconfig)
set -uo pipefail
cd "$(dirname "$0")"
APP_REPO="$(cd "${APP_REPO:-../employee-management}" && pwd)"
CLUSTER="${CLUSTER:-emp-g4}"
export KUBECONFIG="$APP_REPO/.kube/$CLUSTER.kubeconfig"
E=docs/evidence
mkdir -p "$E"
NS=employee-mgmt-dev
hdr() { echo; echo "== $* =="; }
code() { curl -s -o /dev/null -w '%{http_code}' "$1"; }

{
  echo "# G-4 root ApplicationSet + generated Applications - $(date -u +%FT%TZ) - cluster $CLUSTER"
  hdr "root: ApplicationSet (the only GitOps object applied by hand)"
  kubectl -n argocd get applicationset
  echo
  kubectl -n argocd get applicationset cluster-bootstrap \
    -o jsonpath='{range .status.conditions[*]}{.type}={.status}  ({.reason}){"\n"}{end}'
  hdr "Applications it generated (ownerReference = the ApplicationSet)"
  { echo -e "NAME\tOWNER\tSYNC\tHEALTH\tREVISIONS"
    kubectl -n argocd get applications -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.metadata.ownerReferences[0].kind}/{.metadata.ownerReferences[0].name}{"\t"}{.status.sync.status}{"\t"}{.status.health.status}{"\t"}{.status.sync.revisions}{"\n"}{end}'
  } | column -t -s $'\t'
  hdr "where each one comes from + sync policy"
  kubectl -n argocd get applications -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}  source: {.spec.sources[0].repoURL} {.spec.sources[0].chart}{.spec.sources[0].path} @ {.spec.sources[0].targetRevision}{"\n"}  values: {.spec.sources[0].helm.valueFiles[0]}  (ref {.spec.sources[1].ref} = {.spec.sources[1].repoURL} @ {.spec.sources[1].targetRevision}){"\n"}  dest:   {.spec.destination.namespace}{"\n"}  policy: prune={.spec.syncPolicy.automated.prune} selfHeal={.spec.syncPolicy.automated.selfHeal} options={.spec.syncPolicy.syncOptions} retry.limit={.spec.syncPolicy.retry.limit}{"\n"}{end}'
  for app in ingress-nginx metrics-server employee-mgmt-dev; do
    # Argo CD 3.x keeps per-resource health out of .status.resources, so only the sync status shows here
    hdr "resources of $app (sync status)"
    kubectl -n argocd get application "$app" \
      -o jsonpath='{range .status.resources[*]}{.kind}/{.name}{"\t"}{.status}{"\n"}{end}' | column -t -s $'\t'
  done
} > "$E/g4-apps.txt" 2>&1

{
  echo "# G-4 cluster state - $(date -u +%FT%TZ) - cluster $CLUSTER"
  hdr "nodes"; kubectl get nodes -o wide
  hdr "Argo CD"; kubectl -n argocd get pods
  echo; echo "server.insecure = $(kubectl -n argocd get cm argocd-cmd-params-cm -o jsonpath='{.data.server\.insecure}')"
  echo "version: $(curl -s http://argocd.localtest.me:8080/api/version | tr -d '\n' | cut -c1-120)"
  hdr "add-on 1: ingress-nginx (runs on the ingress-ready control-plane node)"
  kubectl -n ingress-nginx get pods -o wide; echo; kubectl -n ingress-nginx get svc; echo; kubectl get ingressclass
  hdr "add-on 2: metrics-server"
  kubectl -n kube-system get deploy metrics-server; echo
  kubectl get apiservice v1beta1.metrics.k8s.io; echo
  kubectl top nodes; echo
  kubectl -n "$NS" top pods
  hdr "application: $NS"
  kubectl -n "$NS" get pods,svc,ingress,pvc,jobs
  echo; echo "Secret db-credentials keys (names only, never values):"
  kubectl -n "$NS" get secret db-credentials -o go-template='{{range $k, $v := .data}}  {{$k}}{{"\n"}}{{end}}'
  echo; echo "images:"
  kubectl -n "$NS" get pods -o jsonpath='{range .items[*]}  {.metadata.name}: {.spec.containers[*].image}{"\n"}{end}'
  hdr "HTTP through ingress-nginx (host port 8080)"
  echo "UI   http://emp.dev.localtest.me:8080/                   -> $(code http://emp.dev.localtest.me:8080/)"
  echo "API  http://api.emp.dev.localtest.me:8080/health         -> $(code http://api.emp.dev.localtest.me:8080/health)"
  echo "API  http://api.emp.dev.localtest.me:8080/api/employees  -> $(code http://api.emp.dev.localtest.me:8080/api/employees)  ($(curl -s http://api.emp.dev.localtest.me:8080/api/employees | grep -o '"id"' | wc -l) employees)"
  echo "Argo CD UI http://argocd.localtest.me:8080/              -> $(code http://argocd.localtest.me:8080/)"
} > "$E/g4-cluster.txt" 2>&1

echo "wrote $E/g4-apps.txt and $E/g4-cluster.txt"
grep -E 'Synced|OutOfSync|Degraded|Progressing|Missing' "$E/g4-apps.txt" | head -5
grep -E ' -> ' "$E/g4-cluster.txt"
