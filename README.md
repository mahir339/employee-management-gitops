# Employee Management: GitOps repository (G-3, Variant M)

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

## Evidence

| File | What it proves |
|---|---|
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
├── bootstrap.sh          # namespace + Secret + kubectl apply apps/<env>.yaml, then wait
├── verify.sh             # read-only: writes g3-apps.txt + g3-envs.txt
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
| Image tag | `1.0.0` | `1.0.0` | `1.0.0` |

**Where the per-environment values live:** these `envs/*/values.yaml` are what's **deployed**.
The chart also has `values-dev|stg|prod.yaml` (from G-1); those are only used by `helm/verify.sh`
to lint and render the chart locally. Change environments **here**.

Prod uses the host names the hand-applied Week 2 namespace `employee-mgmt` had. That namespace was
**deleted on 2026-12-23** so Argo CD's prod could take them over (two Ingresses can't claim the
same host). The Week 2 manifests and evidence remain in the app repo.

## Bootstrap (one-time per environment)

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

## Known limits (handled in later tasks)

- **G-4**: `bootstrap.sh`'s `kubectl apply` per app is replaced by one root Application +
  ApplicationSet (List generator) that also installs ingress-nginx and metrics-server.
- **G-5**: images are still local kind tags (`employee-backend:1.0.0`); CI will push SHA tags to
  GHCR and open a PR here to bump `image.tag`.
- **G-7**: `db-migrate` is still a plain Job (immutable), so a new image tag would need the old Job
  deleted; it becomes a PreSync hook.
- The Secret is created by hand once per namespace. Sealed Secrets or External Secrets would bring
  it under GitOps too; out of scope here.
