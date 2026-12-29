# Employee Management: GitOps repository (G-3, G-4, G-5, Variant M)

Separate GitOps configuration repo for the Employee Management app. It says **what runs in
each environment**; Argo CD makes the cluster match it. The app code and the Helm chart live in
[`employee-management-k8s`](https://github.com/mahir339/employee-management-k8s).

**Task G-3:** separate GitOps repo (`<app>-gitops`) with **one Argo CD Application per
environment**. **Done When:** auto-sync, self-heal and prune enabled; a manual `kubectl edit` is
reverted by Argo CD within about 3 minutes.

**Status: done.** `employee-mgmt-dev`, `employee-mgmt-stg` and `employee-mgmt-prod` are all
**Synced + Healthy** on the `emp-week2` kind cluster, each with automated sync, `prune: true`
and `selfHeal: true`. Manual edits were reverted in **6 s** (dev, `kubectl patch`) and
**1 s** (prod, `kubectl edit`).

**Task G-4:** bootstrap the cluster add-ons (ingress-nginx, metrics-server) and the application
with an **ApplicationSet (List generator)**. **Done When:** one root object bootstraps the add-ons
and the application on a fresh kind cluster.

**Status: done.** On the fresh kind cluster `emp-g4` (only Argo CD installed), a single
`kubectl apply -f bootstrap/appset.yaml` made Argo CD generate 3 Applications (`ingress-nginx`,
`metrics-server`, `employee-mgmt-dev`), and all 3 were **Synced + Healthy 65 s later**: UI, API
and Argo CD UI answer HTTP 200 through the new ingress-nginx, and `kubectl top` works through the
new metrics-server. Details: [G-4: cluster bootstrap with an ApplicationSet](#g-4-cluster-bootstrap-with-an-applicationset).

**Task G-5:** CI in the app repo builds, tests, scans and pushes the images, then **opens a PR in
this repo** that bumps `image.tag`; merging it deploys through Argo CD. **Done When:** end-to-end
demo from code change to running pod with zero manual `kubectl apply`.

**Status: done.** On 2026-12-29 a code change went from `git push` to a **running pod in about
5 min 20 s**: CI tested, scanned and pushed the images and opened PR #2 here, the PR was merged,
and Argo CD rolled the pods. Nobody ran `kubectl apply`; the merge was the only manual step.
Details: [G-5: CI opens the deploy PR, merge deploys](#g-5-ci-opens-the-deploy-pr-merge-deploys).

## Evidence

| File | What it proves |
|---|---|
| [`docs/evidence/g5-before.txt`](docs/evidence/g5-before.txt) | **G-5:** dev **before** the first CI PR was merged: local kind `1.0.0` images (side-loaded, e.g. `employee-backend:1.0.0`), `/api/version` answers `1.0.0` |
| [`docs/evidence/g5-after-pr1.txt`](docs/evidence/g5-after-pr1.txt) | **G-5:** the rollout after merging PR #1 (`deploy(dev): employee-mgmt 9be9b47`): Argo CD syncs the new commit and dev switches to the GHCR images tagged with the git SHA, with no `kubectl` |
| [`docs/evidence/g5-demo.txt`](docs/evidence/g5-demo.txt) | **G-5:** the end-to-end demo: a code change in the app repo → CI → deploy PR here → merge → new pods in dev, with zero manual `kubectl apply` |
| [`docs/evidence/g4-bootstrap.txt`](docs/evidence/g4-bootstrap.txt) | **G-4:** `./bootstrap-cluster.sh` on the fresh `emp-g4` cluster: Argo CD install, Secret, the **one** root `kubectl apply`, then the 3 generated Applications going from nothing → Synced + Healthy in **65 s** |
| [`docs/evidence/g4-apps.txt`](docs/evidence/g4-apps.txt) | **G-4:** the root ApplicationSet (`ParametersGenerated=True`, `ResourcesUpToDate=True`); every Application has **ownerReference `ApplicationSet/cluster-bootstrap`**; source, values file and sync policy of each; every resource each one manages |
| [`docs/evidence/g4-cluster.txt`](docs/evidence/g4-cluster.txt) | **G-4:** Argo CD v3.6.7 pods; ingress-nginx on the `ingress-ready` control-plane node; metrics-server APIService `Available=True` and `kubectl top nodes/pods`; app pods, migration Job Complete, PVCs Bound, Secret key names only; HTTP 200 for UI, API (6 employees) and Argo CD UI |
| [`docs/evidence/g3-apps.txt`](docs/evidence/g3-apps.txt) | `argocd app list`: 3 Applications Synced + Healthy; sync policy as stored in the cluster (`PRUNE true`, `SELF-HEAL true`, `CreateNamespace=true`); `argocd app get` per environment with every resource |
| [`docs/evidence/g3-envs.txt`](docs/evidence/g3-envs.txt) | Per environment: pods, HPA, PDBs, PVCs, Ingress, CronJob, Secret key names (never values), images, and HTTP 200 for UI + API through each environment's own host |
| [`docs/evidence/g3-self-heal-edit-prod.txt`](docs/evidence/g3-self-heal-edit-prod.txt) | **`kubectl edit`** of prod frontend replicas 3 → 5, back to 3 after **1 s**; Deployment events show the scale up and scale down |
| [`docs/evidence/g3-self-heal.txt`](docs/evidence/g3-self-heal.txt) | Dev: frontend patched 1 → 3 at 11:06:36Z, reverted to 1 at 11:06:42Z |
| [`docs/evidence/g3-bootstrap.txt`](docs/evidence/g3-bootstrap.txt) | `./bootstrap.sh stg prod`: namespace, Secret, Application created per environment |

## Layout

```
employee-management-gitops/
├── apps/
│   ├── dev.yaml          # Argo CD Application employee-mgmt-dev
│   ├── stg.yaml          # Argo CD Application employee-mgmt-stg
│   └── prod.yaml         # Argo CD Application employee-mgmt-prod
├── envs/
│   ├── dev/values.yaml   # what differs in dev  (image.tag, hosts, replicas, ...)
│   ├── stg/values.yaml
│   └── prod/values.yaml
├── bootstrap/
│   └── appset.yaml       # G-4 ROOT: ApplicationSet cluster-bootstrap (List generator, 3 elements)
├── addons/
│   ├── ingress-nginx/values.yaml    # G-4: values for the upstream ingress-nginx chart (kind setup)
│   └── metrics-server/values.yaml   # G-4: values for the upstream metrics-server chart
├── bootstrap.sh          # G-3: namespace + Secret + kubectl apply apps/<env>.yaml, then wait
├── bootstrap-cluster.sh  # G-4: fresh cluster -> Argo CD -> Secret -> apply the root -> wait
├── verify.sh             # G-3 read-only: writes g3-apps.txt + g3-envs.txt
├── verify-g4.sh          # G-4 read-only: writes g4-apps.txt + g4-cluster.txt
├── self-heal-test.sh     # kubectl edit -> watch Argo CD revert it
└── docs/evidence/
```

## How it fits together

```mermaid
flowchart LR
    subgraph k8srepo["employee-management-k8s (app repo)"]
      chart["helm/employee-mgmt<br/>templates + values.yaml (defaults)"]
    end
    subgraph gitops["employee-management-gitops (this repo)"]
      apps["apps/dev|stg|prod.yaml<br/>Argo CD Applications"]
      vals["envs/dev|stg|prod/values.yaml"]
    end
    apps -->|"kubectl apply (once, bootstrap.sh)"| argo["Argo CD<br/>(namespace argocd)"]
    argo -->|"source 1: chart"| chart
    argo -->|"source 2: ref values"| vals
    argo -->|"helm template + apply,<br/>self-heal, prune"| dev["employee-mgmt-dev"]
    argo --> stg["employee-mgmt-stg"]
    argo --> prod["employee-mgmt-prod"]
```

Each Application has **two sources** (a *multi-source* Application):
1. the **chart** from the app repo (`helm/employee-mgmt` at `main`), and
2. **this repo** as `ref: values`, so the chart can use `$values/envs/<env>/values.yaml`.

Argo CD renders `helm template` with `values.yaml` (chart defaults) + `envs/<env>/values.yaml`
on top, and applies the result to the environment's namespace.

**Why two repos:**
- **App repo** = how to build and package the app (code, Dockerfiles, chart). Changes go
  through code review and CI.
- **GitOps repo** = what runs where (which image tag in which environment). It's the only
  thing Argo CD watches for environment changes, and in **G-5** CI opens a PR here to bump
  `image.tag`. A rollback is a `git revert` in this repo, without touching the app code.
- Different people can get write access to each (developers vs release/ops).

**Why multi-source and not a copy of the chart here:** one chart, no copies that drift.
The env files stay tiny (only the differences), and a chart fix reaches all environments.

## The Application, line by line (`apps/dev.yaml`)

| Line | Meaning |
|---|---|
| `apiVersion: argoproj.io/v1alpha1`, `kind: Application` | Argo CD's custom resource (CRD installed in G-2) |
| `metadata.name: employee-mgmt-dev` | Name shown in `argocd app list` and the UI |
| `metadata.namespace: argocd` | Applications must live in Argo CD's own namespace to be picked up |
| `spec.project: default` | Argo CD project (allowed repos/clusters/namespaces); `default` allows everything |
| `sources:` | Multi-source: a list instead of a single `source` |
| `- repoURL: …employee-management-k8s.git` | Source 1: the app repo with the chart |
| `targetRevision: main` | Follow the `main` branch (Argo CD resolves it to a commit SHA each time) |
| `path: helm/employee-mgmt` | Folder with `Chart.yaml`, so Argo CD renders it as a Helm chart |
| `helm.releaseName: employee-mgmt-dev` | Helm release name used during rendering (Argo CD doesn't run `helm install`, so `helm list` shows nothing) |
| `helm.valueFiles: [$values/envs/dev/values.yaml]` | Values file from the source with `ref: values`, applied on top of the chart's `values.yaml` |
| `- repoURL: …employee-management-gitops.git` | Source 2: this repo |
| `ref: values` | Not deployed itself; only gives other sources the `$values` prefix |
| `destination.server: https://kubernetes.default.svc` | The cluster Argo CD runs in |
| `destination.namespace: employee-mgmt-dev` | Namespace the chart's objects go to (`.Release.Namespace` in the templates) |
| `syncPolicy.automated` | Sync on every Git change without a person pressing Sync |
| `prune: true` | A resource removed from Git is deleted from the cluster (otherwise only marked as extra) |
| `selfHeal: true` | A change made in the cluster (not in Git) is reverted to the Git version |
| `syncOptions: [CreateNamespace=true]` | Create the destination namespace if it's missing |

stg and prod are identical except for the names, `releaseName`, the values path and the namespace.

Note: `argocd app get` prints `Sync Policy: Automated (Prune)` and doesn't mention self-heal in
that line. The cluster object has it (`SELF-HEAL true` in `g3-apps.txt`), and the tests prove it.

## How fast is "within ~3 minutes"?

| Change | Who notices | How fast |
|---|---|---|
| **Manual change in the cluster** (`kubectl edit/scale/patch`) | The application controller **watches** every managed resource, so the change triggers an immediate compare; with `selfHeal` it re-applies Git | **Seconds** (measured 1 s and 6 s) |
| **New commit in Git** | The controller re-reads Git every `timeout.reconciliation` = **120 s + up to 60 s jitter** (Argo CD 3.x default) | **About 2–3 minutes**, or right away with a webhook or `argocd app get <app> --refresh` |

So the "~3 minutes" in the task is the **upper bound**: the periodic reconcile catches any drift
even if a watch event were missed.

## Environments

The values files override only what differs from the chart defaults (`helm/employee-mgmt/values.yaml`).

| | dev | stg | prod |
|---|---|---|---|
| Namespace | `employee-mgmt-dev` | `employee-mgmt-stg` | `employee-mgmt-prod` |
| UI / API host (`:8080` on kind) | `emp.dev.localtest.me` / `api.emp.dev…` | `emp.stg.localtest.me` / `api.emp.stg…` | `emp.localtest.me` / `api.emp.localtest.me` |
| Backend | 1 pod, no HPA | HPA 2–4 | HPA 3–8, limits 1 CPU / 512Mi |
| Frontend | 1 | 2 | 3 |
| PDBs | no | yes | yes |
| MySQL volume | 1Gi | 2Gi | 5Gi |
| Nightly backup | off | 03:00, keep 3 | 02:00, keep 14, 5Gi PVC |
| Image tag | CI-managed: `ghcr.io/mahir339/employee-*:<git sha>` | `1.0.0` (local kind images on `emp-week2`) | `1.0.0` (local kind images on `emp-week2`) |

**Where the per-environment values live:** these `envs/*/values.yaml` are what's **deployed**.
The chart also has `values-dev|stg|prod.yaml` (from G-1); those are only used by `helm/verify.sh`
to lint and render the chart locally. Change environments **here**.

Prod uses the host names the hand-applied Week 2 namespace `employee-mgmt` had. That namespace was
**deleted on 2026-12-23** so Argo CD's prod could take them over (two Ingresses can't claim the
same host). The Week 2 manifests and evidence remain in the app repo.

## Bootstrap (G-3, one-time per environment, `emp-week2` cluster)

```bash
cd ~/k8s-week2-employee-mgmt/employee-management-gitops
argocd login argocd.localtest.me:8080 --grpc-web --plaintext --username admin   # once
./bootstrap.sh dev stg prod
```

Per environment, `bootstrap.sh`:
1. creates the namespace (the Secret needs it to exist first),
2. creates the Secret **`db-credentials`** with random passwords via `create-secret.sh` from the app
   repo. Passwords are **never in Git**; the chart only refers to the Secret by name,
3. runs `kubectl apply -f apps/<env>.yaml`. That's the **only** `kubectl apply`; from then on Argo CD
   syncs everything from Git,
4. waits until Argo CD reports the app Synced + Healthy.

`CreateNamespace=true` stays in the Applications, so they also work where the namespace doesn't
exist yet (the G-4 ApplicationSet on a fresh cluster).

**Backup PVC and health:** the `standard` StorageClass binds a volume only when the first pod uses
it (`WaitForFirstConsumer`). Until the first nightly backup runs, `mysql-backups` stays `Pending`,
and Argo CD shows the app as **Progressing**. After bootstrap, one first backup was run in stg and
prod (`kubectl create job --from=cronjob/mysql-backup mysql-backup-initial`), which bound the PVCs
and made both apps Healthy.

## Re-run the checks

```bash
./verify.sh                    # read-only: app list, sync policy, every environment + HTTP checks
./self-heal-test.sh prod 5     # kubectl edit frontend replicas -> 5, watch Argo CD revert it
```

## G-4: cluster bootstrap with an ApplicationSet

G-3 needed a ready cluster (ingress-nginx and metrics-server installed by hand in Week 2) and one
`kubectl apply` per environment. In G-4 the **cluster add-ons come from Git too**, and the whole
thing hangs off **one root object**: the ApplicationSet `cluster-bootstrap` in
[`bootstrap/appset.yaml`](bootstrap/appset.yaml).

```mermaid
flowchart LR
    root["bootstrap/appset.yaml<br/>ApplicationSet cluster-bootstrap<br/>(List generator, 3 elements)"]
    root -->|"kubectl apply (once)"| asc["applicationset-controller"]
    asc -->|"element 1"| a1["Application ingress-nginx"]
    asc -->|"element 2"| a2["Application metrics-server"]
    asc -->|"element 3"| a3["Application employee-mgmt-dev"]
    a1 -->|"Helm chart 4.15.1 +<br/>$values/addons/ingress-nginx/values.yaml"| n1["ns ingress-nginx"]
    a2 -->|"Helm chart 3.12.2 +<br/>$values/addons/metrics-server/values.yaml"| n2["ns kube-system"]
    a3 -->|"helm/employee-mgmt (app repo) +<br/>$values/envs/dev/values.yaml"| n3["ns employee-mgmt-dev"]
```

### Run it on a fresh cluster

```bash
cd ~/k8s-week2-employee-mgmt/employee-management-gitops
./bootstrap-cluster.sh        # CLUSTER=emp-g4 by default, its own kubeconfig
./verify-g4.sh                # read-only: writes docs/evidence/g4-apps.txt + g4-cluster.txt
```

`bootstrap-cluster.sh` (every step is skipped or harmless if already done):

| Step | What | Why it's not in Git |
|---|---|---|
| 0 | kind cluster `emp-g4` from the app repo's `k8s/kind/kind-config.yaml` (3 nodes, `ingress-ready` label, host ports 8080/8443), own kubeconfig `.kube/emp-g4.kubeconfig`; local app images loaded if missing | The cluster has to exist before anything can run in it; images are local kind tags until G-5 pushes them to GHCR |
| 1 | Argo CD v3.6.7 (`kubectl apply --server-side`, same as G-2) + `server.insecure=true` | Argo CD can't install itself |
| 2 | namespace `employee-mgmt-dev` + Secret `db-credentials` (random, via the app repo's `create-secret.sh`) | Passwords never go to Git |
| 3 | **`kubectl apply -f bootstrap/appset.yaml`**: the root, the only GitOps object applied by hand | This *is* the Git content |
| 4 | Wait until all 3 generated Applications are Synced + Healthy (polls every 10 s, 15 min limit) | |
| 5 | Argo CD's own Ingress (`argocd/argocd-ingress.yaml` in the app repo) | Needs the ingress-nginx that step 3 installed |

Measured on 2026-12-25 ([`g4-bootstrap.txt`](docs/evidence/g4-bootstrap.txt)), root applied at 06:12:14Z:

| Time | ingress-nginx | metrics-server | employee-mgmt-dev |
|---|---|---|---|
| +1 s | not generated yet | not generated yet | not generated yet |
| +11 s | Synced / Progressing | Synced / Progressing | Synced / Progressing |
| +43 s | Synced / Progressing | **Synced / Healthy** | Synced / Progressing |
| +54 s | **Synced / Healthy** | Synced / Healthy | Synced / Progressing |
| +64 s | Synced / Healthy | Synced / Healthy | **Synced / Healthy** |

Whole script including the Argo CD install: **136 s**.

### `bootstrap/appset.yaml`, line by line

| Line | Meaning |
|---|---|
| `kind: ApplicationSet` | CRD of Argo CD's **applicationset-controller**: a *template* for Applications plus a *generator* that supplies the values. The controller creates, updates and deletes the Applications so they always match |
| `metadata.name: cluster-bootstrap`, `namespace: argocd` | The root's name; like Applications, it must live in Argo CD's namespace |
| `goTemplate: true` | Use Go templates (`{{ .name }}`, `if`/`else`) instead of the older plain `{{name}}` substitution |
| `goTemplateOptions: ["missingkey=error"]` | A misspelt key fails the render instead of silently becoming an empty string |
| `generators: - list: elements:` | **List generator**: the parameter sets are written inline. **One element = one Application** |
| element `name` | Application name and Helm release name (`ingress-nginx`, `metrics-server`, `employee-mgmt-dev`) |
| element `namespace` | Destination namespace (`kube-system` for metrics-server, as upstream expects) |
| element `repoURL`, `targetRevision` | For a Helm repo: the chart repository and **chart version** (`4.15.1`, `3.12.2`, pinned). For Git: the repo and branch (`main`) |
| element `sourceType`, `chartOrPath` | `helm` → `chartOrPath` is a chart name; `git` → it's a folder (`helm/employee-mgmt`) |
| element `valuesFile` | Values file **in this repo**, so even upstream charts are configured from our Git |
| `template.metadata.name: "{{ .name }}"` | Every generated Application is named after its element |
| `template.spec.project: default`, `destination.server: https://kubernetes.default.svc` | Same cluster Argo CD runs in |
| `destination.namespace: "{{ .namespace }}"` | Per-element namespace |
| `syncPolicy.automated.prune / selfHeal: true` | Same as G-3, for **every** generated Application: Git changes are applied, extra objects deleted, manual drift reverted |
| `syncOptions: [CreateNamespace=true]` | Creates `ingress-nginx` (and `employee-mgmt-dev` if missing); `kube-system` already exists and is left alone |
| `retry: limit 5`, `backoff 5s ×2, max 3m` | A failed sync is retried (5 s, 10 s, 20 s, …): covers start-up races on a fresh cluster |
| `templatePatch: \|` | A Go-templated YAML **string** merged on top of `template`. Needed because `template` must be valid typed YAML, and an `if`/`else` (chart *or* path) can't be written there |
| `{{- if eq .sourceType "helm" }} chart: …{{- else }} path: …{{- end }}` | Helm repo sources need `chart:`, Git sources need `path:` |
| `helm.releaseName: {{ .name }}` | Release name used while rendering (object names like `ingress-nginx-controller` come from it) |
| `valueFiles: [$values/{{ .valuesFile }}]` | Values file from the source with `ref: values` |
| second source `repoURL: …employee-management-gitops.git`, `ref: values` | This repo, only as the `$values` prefix (multi-source, same as G-3) |

### The add-on values

`addons/ingress-nginx/values.yaml` (the kind setup from Week 2, now as Helm values):

| Value | Why |
|---|---|
| `controller.kind: Deployment`, `updateStrategy.type: Recreate` | One controller; the old pod frees host ports 80/443 before the new one starts (two pods can't bind the same hostPort) |
| `hostPort.enabled: true`, ports 80/443 | Binds the node's ports 80/443, which kind maps to host 8080/8443 |
| `service.type: NodePort` | kind has no cloud load balancer |
| `publishService.enabled: false` + `extraArgs.publish-status-address: localhost` | `kubectl get ingress` shows `ADDRESS localhost` instead of waiting for an LB IP |
| `watchIngressWithoutClass: true` | Also serves Ingresses without `ingressClassName` |
| `nodeSelector: ingress-ready: "true"` + control-plane tolerations | Runs only on the control-plane node, the one with `extraPortMappings` |
| `admissionWebhooks.enabled: false` | No webhook Jobs/hooks to wait for on a fresh cluster, and Ingresses are accepted even before the controller is running |

`addons/metrics-server/values.yaml`: `--kubelet-insecure-tls`, because kind's kubelets use
self-signed certificates.

### Ordering: add-ons before the app?

All three Applications are generated at the same moment and sync **in parallel**. That is safe
here, because nothing the app applies needs an add-on to be *running*:
- the ingress-nginx admission webhook is off, so the app's Ingress is accepted at once and starts
  routing as soon as the controller is up (+54 s; the app became Healthy at +64 s),
- metrics-server only feeds HPA metrics (dev has no HPA; elsewhere the HPA would show
  `<unknown>` for a few seconds),
- `retry` re-runs any sync that does fail during start-up.

A strict order would need ApplicationSet **Progressive Syncs** (`strategy: RollingSync`, steps
chosen by label), an optional feature that is off by default in Argo CD. It isn't needed for this
cluster, so it's not used.

### Why an ApplicationSet (List generator) and not App-of-Apps

| | ApplicationSet + List generator (this repo, Variant M) | App-of-Apps (Variant A) |
|---|---|---|
| Root | An ApplicationSet | A normal Application whose folder contains child Application YAMLs |
| Children | Generated from one template, one per list element | Each child written out in full |
| Same policy everywhere | Guaranteed (one template) | By copy-paste |
| Add an add-on | Add one 7-line element to the list | Add a whole Application file |
| Root changed in Git | Re-run `kubectl apply -f bootstrap/appset.yaml`; nothing syncs the root itself | The parent Application syncs it |

Deleting the root deletes the generated Applications (they carry an `ownerReference` to it, see
`g4-apps.txt`).

### Notes for the `emp-g4` cluster

- **Argo CD admin password:** step 1 is a fresh install, so the password is the generated one in
  `argocd-initial-admin-secret`. Repeat the G-2 hygiene once: `argocd login argocd.localtest.me:8080
  --grpc-web --plaintext --username admin`, `argocd account update-password`, then
  `kubectl -n argocd delete secret argocd-initial-admin-secret`.
- **Ports:** `emp-g4` and `emp-week2` both publish host ports **8080/8443**, so only one can run.
  kind's restart policy is `on-failure`, and a stopped kind node counts as failed, so after a WSL
  restart on 2026-12-25 Docker brought `emp-week2` back, it took port 8080 first, and `emp-g4`'s
  control plane couldn't start. `emp-week2` and `devops-store` are now stopped with
  `docker update --restart=no` (`docker start` still works whenever they're needed).
- **Scope:** `emp-g4` runs **dev only** (smallest RAM footprint). stg and prod from G-3 are the
  hand-applied `apps/stg.yaml` / `apps/prod.yaml` on `emp-week2`; to manage them here too, add two
  list elements.

## G-5: CI opens the deploy PR, merge deploys

The app repo's workflow
[`.github/workflows/ci-gitops.yml`](https://github.com/mahir339/employee-management-k8s/blob/main/.github/workflows/ci-gitops.yml)
tests, builds, scans and pushes the images, and its last job (`gitops-pr`) opens a PR **in this
repo**. Merging that PR is the deployment. The job-by-job explanation of the workflow is in the
app repo: [`docs/g5-ci-gitops.md`](https://github.com/mahir339/employee-management-k8s/blob/main/docs/g5-ci-gitops.md).
This section covers the part that happens here.

```mermaid
sequenceDiagram
    actor dev as Developer
    participant app as employee-management-k8s (app repo)
    participant ci as GitHub Actions (ci-gitops)
    participant ghcr as GHCR
    participant gitops as employee-management-gitops (this repo)
    participant argo as Argo CD (employee-mgmt-dev on emp-g4)
    participant pods as Pods (ns employee-mgmt-dev)
    dev->>app: push to main (backend/, frontend/ or the workflow)
    app->>ci: start ci-gitops
    ci->>ci: tests, build both images, Trivy scan
    ci->>ghcr: push employee-backend and employee-frontend, tag = full git SHA
    ci->>gitops: branch ci/dev-SHORT, commit envs/dev/values.yaml, open PR
    dev->>gitops: review and merge the PR into main
    argo->>gitops: poll main (every 120 s + up to 60 s jitter)
    argo->>pods: render chart + apply, rolling update, new db-migrate Job
    pods->>ghcr: pull the images with the new tag
```

Nobody runs `kubectl` in this flow: the only change anyone makes is a Git merge.

### What a CI PR looks like

| Field | Value |
|---|---|
| Branch | `ci/dev-<short sha>` (first 7 characters of the app commit) |
| Title | `deploy(dev): employee-mgmt <short sha>` |
| Commit | by `github-actions[bot]`: `chore(dev): deploy <short> (image.tag <sha>)` |
| Files | **only** `envs/dev/values.yaml` |
| Body | both image refs, the app commit message, the workflow run URL |
| Opened when | a push to the app repo's `main` touches `backend/`, `frontend/` or the workflow, and tests, build, Trivy scan and both pushes all passed. PRs to the app repo run the checks but push nothing and open no PR here |
| Auth | fine-grained token, Actions secret `GITOPS_TOKEN` in the app repo: **only this repository**, Contents read/write + Pull requests read/write. It can't touch anything else |

CI sets exactly these three lines under `image:` in `envs/dev/values.yaml` (values as merged in
PR #1; the comment is only added here):

```yaml
image:
  tag: "9be9b47de9f2741494449651fab637db4fdbf0c4"   # full git SHA of the app commit
  backend: ghcr.io/mahir339/employee-backend
  frontend: ghcr.io/mahir339/employee-frontend
```

Both images get the same tag: one app commit = one tag. **PR #1**
(`deploy(dev): employee-mgmt 9be9b47`) was the first one; it also switched dev from the local
kind images (`employee-backend:1.0.0`, side-loaded) to GHCR, which is why CI sets the two image
lines too. In that PR `yq` also reformatted the file once (removed blank lines, the spacing of one
comment); that's cosmetic, and later PRs change only the `tag` line.

### Review and merge

1. Check that the diff touches only `envs/dev/values.yaml` and that the tag is the app commit named
   in the PR body. The linked workflow run is green by construction: the PR is only opened after
   tests, scan and push succeeded.
2. Merge. Either in the GitHub UI, or from the terminal as a fast-forward of `main` (that's how
   PR #1 was merged; GitHub then shows the PR as merged):

```bash
cd ~/k8s-week2-employee-mgmt/employee-management-gitops
git fetch origin
git switch main
git merge --ff-only origin/ci/dev-<short sha>
git push origin main
```

### How long until it's live

Argo CD's `employee-mgmt-dev` Application (generated by the G-4 ApplicationSet on `emp-g4`) tracks
this repo's `main`. It notices the merge commit within **about 2–3 minutes** (reconcile every
120 s + up to 60 s jitter, see [How fast is "within ~3 minutes"?](#how-fast-is-within-3-minutes)),
or right away with `argocd app get employee-mgmt-dev --refresh`. It then renders the chart with
the new tag and rolls the pods. To watch it (read-only):

```bash
argocd app get employee-mgmt-dev
kubectl -n employee-mgmt-dev get pods,jobs
curl -s http://api.emp.dev.localtest.me:8080/api/version   # was 1.0.0 before G-5
```

CI passes the git SHA to both image builds as the `APP_VERSION` build arg.

**Migration Job:** chart 0.2.0 (app repo) names the migration Job `db-migrate-<tag>`, so every
deploy runs a **fresh** migration Job and Argo CD prunes the old one (a Job's pod template is
immutable, so the same Job can't be updated to a new image). Verified: Argo CD replaced
`db-migrate` with `db-migrate-1-0-0` by itself.

### Promotion to stg and prod

CI only ever bumps **dev**. To promote, open a normal PR that copies the tested `image.tag` (and
the two image repo lines `image.backend` / `image.frontend`) from `envs/dev/values.yaml` into
`envs/stg/values.yaml`, later `envs/prod/values.yaml`. Merging it is a **human decision**, and
Argo CD deploys it exactly like dev. The image is not rebuilt: stg and prod run the same image
that was tested in dev.

### Rollback

`git revert` the deploy commit in this repo and push it to `main` (or open a PR with the revert).
Argo CD syncs back to the previous tag within the same 2–3 minutes. The app code isn't touched.

### Why a PR instead of CI committing to `main`

| Reason | What the PR gives |
|---|---|
| Review / approval gate | A person decides when an environment changes. CI only pushes `ci/dev-*` branches, never `main` |
| Audit trail | Who merged what and when, which images, the app commit message and the workflow run, all in one place |
| Easy revert | One deploy = one commit, so `git revert` (or GitHub's Revert button) undoes exactly that deploy |

### Why only dev is automatic

dev is where every change lands first, so it gets fast feedback. stg and prod should only get a
tag that has already run in dev, and only when someone decides so; an automatic bump there would
send every commit on `main` straight to production. Promoting by PR keeps that decision in Git,
with the same review, audit trail and revert.

### Demo results

A one-line code change in the app repo (`/api/version` also returns the service name, plus its
test), from push to running pod, on 2026-12-29 ([`g5-demo.txt`](docs/evidence/g5-demo.txt)):

| Time (UTC) | Since push | Step |
|---|---|---|
| 04:38:17 | 0 | `git push` of app commit `4049e7d` to `main` |
| 04:42:47 | +4 min 30 s | CI done: 16 backend + 7 frontend tests, both images built, Trivy clean, `ghcr.io/mahir339/employee-{backend,frontend}:4049e7d…` on GHCR |
| 04:42:49 | +4 min 32 s | CI pushed branch `ci/dev-4049e7d` and opened **PR #2** here; its diff is the `tag` line only |
| 04:42:50 | +4 min 33 s | PR #2 merged (fast-forward of `main`) |
| 04:43:15 | +4 min 58 s | Argo CD synced `employee-mgmt-dev` to GitOps commit `1cb69b2` (its poll came 25 s after the merge) |
| 04:43:39 | **+5 min 22 s** | **Synced + Healthy**: new backend and frontend pods on the GHCR images, Job `db-migrate-4049e7d…` Complete |

Proof that the running pod is that commit:

```
GET http://api.emp.dev.localtest.me:8080/api/version
{"service":"employee-directory-api","version":"4049e7d064b10629205b0c37625fce92d7a8c667","pod":"backend-64d46d45df-gvjkx"}
```

The new `service` field is the code change, and `version` is the commit SHA CI baked into the
image. UI and API answered HTTP 200 afterwards.

Before the demo, **PR #1** switched dev from the local `1.0.0` images to GHCR
([`g5-before.txt`](docs/evidence/g5-before.txt), [`g5-after-pr1.txt`](docs/evidence/g5-after-pr1.txt)):
merged 04:33:45Z, Argo CD synced at 04:36:43Z (2 min 58 s later, a normal poll interval), dev
Healthy at 04:37:03Z on `ghcr.io/mahir339/employee-*:9be9b47…`.

## Known limits (handled in later tasks)

- **G-7**: `db-migrate` is still a plain Job. Since chart 0.2.0 it's named `db-migrate-<tag>`, so
  each new tag gets a fresh Job and Argo CD prunes the old one; in G-7 it becomes a PreSync hook.
- stg/prod still use local kind images on the stopped `emp-week2` cluster; promoting them means
  copying the dev tag + GHCR image lines by PR.
- The Secret is created by hand once per namespace. Sealed Secrets or External Secrets would bring
  it under GitOps too; out of scope here.
