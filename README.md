# Employee Management — GitOps Configuration Repository (G-3)

Separate GitOps configuration repository for the Employee Management application (Variant M).

## Repository Layout
* `apps/{dev,stg,prod}.yaml` — Argo CD `Application` manifests (one per environment) using **multi-source** (`spec.sources`):
  * **Source 1:** Helm chart from `https://github.com/mahir339/employee-management-k8s.git` (`helm/employee-mgmt`).
  * **Source 2:** Environment values from this repo (`ref: values` → `$values/envs/<env>/values.yaml`).
* `envs/{dev,stg,prod}/values.yaml` — Environment-specific overrides (namespace, Ingress hosts, replicas, resources, and image tags).
* `docs/evidence/` — Captured command output proving live sync and self-heal.

## Sync Policy
Every `Application` enables:
* `automated.prune: true` — Removes cluster resources deleted from Git.
* `automated.selfHeal: true` — Automatically reverts manual `kubectl` edits/scales back to the Git state.
* `syncOptions: [CreateNamespace=true]` — Creates the target namespace if missing.

## Secrets Handling
Database credentials (`db-credentials`) are **never** stored in Git. They are created out-of-band in each target namespace via `NS=employee-mgmt-dev ./scripts/create-secret.sh` in `employee-management-k8s`.

## Evidence
* `docs/evidence/g3-apps.txt` — `argocd app list` and `argocd app get employee-mgmt-dev` showing `Synced` and `Healthy`.
* `docs/evidence/g3-self-heal.txt` — Smoke test (`HTTP 200` on frontend and backend) plus manual drift test (`frontend` patched from `1` → `3` replicas at `11:06:36Z`, automatically reverted to `1` by Argo CD at `11:06:42Z`).
