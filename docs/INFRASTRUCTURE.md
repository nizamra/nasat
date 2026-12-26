# Nasat infrastructure

Last reviewed **2026-12-22**. OpsDecoded review baseline on `master` was `3aca963490ffcdd751b935c9cc053ab97268af2b`. The OpsDecoded provisioning and monitoring changes below are local pending edits. Staging references use cached `origin/staging` at `dbb126063a36e9b4c8ede2861057bd289ba4affa`. Paths below are relative to the Nasat root.

**Evidence boundary.** This is a local Git review. The manifests describe desired state. Remote revisions, Terraform state, cluster health, effective settings, access and backups were not checked. [README.md](../README.md) introduces the Django and React application. Its n8n, Alertmanager and placement descriptions lag the reviewed files. The [roadmap](../.meta/nasat-roadmap-2026-11-19.md) records historical observations.

## Node preparation and ownership

`ansible-k3s/ansible.cfg` selects `inventory.yaml`. Groups `k3s_master` and `k3s_worker` contain one host each. `group_vars/all.yml` pins K3s `v1.35.4+k3s1`. `requirements.yml` lists the community.general collection. Tasks live in numbered playbooks, with no tracked role tree.

| Order in `ansible-k3s/playbooks/site.yaml` | Responsibility |
| --- | --- |
| `00-sudo.yaml` through `04-k3s-prereq.yaml` | Sudo, base packages, UFW, SSH hardening and Longhorn prerequisites including iSCSI |
| `05-k3s-master.yaml`, `06-k3s-worker.yaml` | Install one schedulable server and join one agent. Set `node-role.kubernetes.io/master=master` and `node-role.kubernetes.io/worker=worker` |
| `07-tailscale.yaml`, `08-k3s-tailscale.yaml` | Set up Tailscale, API certificate names and remote kubeconfig |
| `09-argocd-bootstrap.yaml` | Prepare the Infisical bootstrap Secret, install patched Argo CD, prepare namespaces and apply the root Application |
| `10-infisical-bootstrap.yaml` | Run from localhost, prepare app namespaces and reviewer credentials, bootstrap Infisical, write private Terraform inputs, **auto-apply Terraform** and refresh applications |

The roadmap reports about 15 GiB RAM on master and 5.7 GiB on worker, with past worker power loss. A single server is a control-plane failure risk. Master selectors concentrate Argo CD, Infisical, PostgreSQL, MinIO, OmniRoute, Grafana and Alertmanager there. n8n depends on worker availability. Confirm current labels, allocatable resources and usage before placing more workloads.

## GitOps map

`argocd/app-of-apps.yaml` targets the local cluster, project `default`, namespace `argocd`. It reads the top level of `argocd/` on `master` and excludes `loki-stack.yaml`. Place new child Application files directly there. The root reconciles automatically. Review each child sync policy separately. Removing tracked resources or changing exclusions can delete data. Review the diff, finalizers and PVC retention first.

| Application file under `argocd/` | Destination and sources |
| --- | --- |
| `longhorn.yaml` (wave −30) | `longhorn-system` from `infrastructure/longhorn/kustomization.yaml`, Helm chart v1.12.1 plus storage resources and CSI patch |
| `infisical-operator.yaml` (−25) | `infisical`, secrets-operator 0.11.11 plus `infrastructure/infisical-operator/` values and manifests |
| `prometheus-stack.yaml` (−20) | `monitoring`, kube-prometheus-stack 84.5.0 with `infrastructure/monitoring/` values, dashboards and alerting |
| `infisical.yaml` (−10) | `infisical` from `infisical/`, excluding `secret.yaml` |
| `argocd-self.yaml` | `argocd` from `infrastructure/argocd/kustomization.yaml` and `install.yaml`. Patches set master placement, NodePort, HTTP serving and Kustomize Helm support |
| `nasat-master.yaml`, `nasat-staging.yaml` | Recursive `k8s/` from `master` into `nasat` and `staging` into `nasat-staging` respectively |
| `playground.yaml` | Recursive `k8s-playground/` into `playground` with explicit `gotify`, `homepage` and `n8n` namespaces. Excludes `immich/*`. No Application points at `k8s-disabled-apps/` |
| `omniroute.yaml` | `omniroute` from `k8s-omniroute/` |
| `opsdecoded.yaml` | `opsdecoded` from the OpsDecoded repository on `master`, path `infrastructure/kubernetes/overlays/nasat`. The baseline is manual. A separate local edit enables automated pruning and self-healing. |
| `vpa.yaml` | `vpa` from chart 5.1.0 and `infrastructure/vpa/` |

Unmarked children have no explicit wave. Check dependency readiness independently. `.github/workflows/build-docker-push-*.yaml` covers application image delivery. `.github/workflows/validate.yaml` defines YAML, Kubernetes/Helm, Terraform, Ansible, secret, Actions and Trivy checks.

## Networking and service discovery

`ansible-k3s/playbooks/02-firewall.yaml` allows pod and Service ranges `10.42.0.0/16` and `10.43.0.0/16`, web ports 80/443, LAN NodePorts 30080/30081 and LAN access to the master's API on 6443. Verify actual routing, policies and firewall state. Manifests expect Traefik. Some Ingresses rely on the default class. The roadmap describes client hosts-file entries for `*.nasat.local`. Verify each hostname and TLS separately.

Use `<service>.<namespace>.svc.cluster.local` across namespaces after confirming cluster DNS. The examples below use declared Service ports. Reachability, authorization and encryption require separate checks.

| Namespace | Services and ingress | Evidence |
| --- | --- | --- |
| `nasat` | `nasat.local` → `frontend:80` (NodePort 30080). Nginx proxies API, admin and static routes to `backend:8000` and media to `minio:9000` | `k8s/ingress/nasat-ingress.yaml`, `k8s/frontend/service.yaml`, `frontend/nginx.conf`, `k8s/backend/service.yaml` |
| `nasat-staging` | Cached staging uses `staging.nasat.local`, frontend NodePort 30081, backend 8000, its own postgres and minio Services | Staging `k8s/ingress/` and component `service.yaml` files |
| `gotify`, `homepage`, `n8n` | Each has a namesake Service on 80 and `<name>.nasat.local`. Homepage targets 3000, n8n targets 5678 | `k8s-playground/<name>/service.yaml` and `ingress.yaml` |
| `omniroute` | `omniroute.nasat.local` → `omniroute-nodeport:20128` (NodePort 30128). Check firewall access separately | `k8s-omniroute/service.yaml` and `ingress.yaml` |
| `infisical` | `infisical.nasat.local` → `infisical:8080`. Dedicated `postgres:5432` and `redis:6379` support Infisical | `infisical/service.yaml`, `ingress.yaml`, `postgres.yaml`, `redis.yaml` |
| Platform UIs | `argo.nasat.local`, `longhorn.nasat.local`, `prometheus.nasat.local` and `grafana.nasat.local` | `infrastructure/argocd/argocd-ingress.yaml` and the Longhorn and monitoring values below |

## Data and automation

**PostgreSQL.** `k8s/postgres/postgres.yaml` declares one PostgreSQL 16 StatefulSet replica on master. `k8s/postgres/service.yaml` exposes `postgres.nasat.svc.cluster.local:5432`. Database and user come from `k8s/backend/backend-config.yaml` and the password from `backend-secrets` key `POSTGRES_PASSWORD`. The `pgdata` template requests 5 GiB ReadWriteOnce (RWO), class unspecified. `k8s/backend/migrate-job.yaml` runs in wave 1. For another project, verify connection headroom, backup coverage and permission to create an isolated database and role.

**MinIO.** `k8s/minio/minio.yaml` defines one master-pinned Deployment with Recreate strategy. `service.yaml` exposes `minio.nasat.svc.cluster.local` on 9000 (S3 API) and 9001 (console). `pvc.yaml` requests 14 GiB RWO on `longhorn-critical` at `/data`. `backend/config/settings.py` defaults to the HTTP API and `nasat-media`. The setup container requests anonymous downloads for that bucket. The manifest contains literal root credential fields. Treat them as sensitive and review exposure with the owner. Use a separate private bucket and restricted identity for unpublished content.

**n8n.** `k8s-playground/n8n/deployment.yaml` declares one worker replica of `n8nio/n8n:1.123.55`, time zone `Asia/Jerusalem`, requests 100m CPU and 256 MiB, limits 1 CPU and 1 GiB. In the same directory, `configmap.yaml` specifies HTTP, insecure cookies, SQLite and regular execution. `pvc.yaml` requests 5 GiB RWO at `/home/node/.n8n` with no explicit class. `service.yaml` gives `http://n8n.n8n.svc.cluster.local:80`. Verify workflow permissions, API access, webhook reachability, execution retention and recovery before relying on weekly runs.

## Terraform and secret delivery

`terraform/infisical/` owns Infisical resources and Kubernetes identity-reference Secrets. Node installation belongs to Ansible and workload reconciliation to Argo CD. `providers.tf` pins Infisical, Kubernetes and Random providers. See `variables.tf` and `terraform.tfvars.example` for inputs. No remote backend is declared here. Confirm state custody and access before any Terraform operation.

| Terraform file | Declared ownership | Operator source → Kubernetes Secret |
| --- | --- | --- |
| `main.tf` | Backend project, separate identities and generated database passwords for staging and production | `nasat-backend` environments `prod` and `staging` → `backend-secrets` in the respective namespaces |
| `n8n.tf` | n8n project, identity, encryption key and webhook URL inputs | `n8n-homelab/staging` → `n8n-secrets` |
| `monitoring.tf` | Monitoring project, identity and alert delivery inputs | `monitoring/prod` → `alertmanager-secrets` |
| `gotify.tf`, `omniroute.tf` | Projects and identities. Verify secret population separately | `gotify/staging` → `gotify-secrets` and `omniroute/prod` → `omniroute-secrets` |
| `immich.tf` | Commented definitions | Excluded application |

1. Bootstrap prepares `infisical-secrets` for the server and its database. See `infisical/deployment.yaml` and `infisical/secret.yaml.example`. Keep real values and bootstrap files private.
2. `infrastructure/infisical-operator/manifests/infisical-connection.yaml` points to `http://infisical.infisical.svc.cluster.local:8080`. `token-reviewer.yaml` binds the reviewer to `system:auth-delegator`.
3. Terraform binds identities to namespaces and reader ServiceAccounts and writes identity IDs into Kubernetes Secrets. For example, `k8s-playground/n8n/infisical-auth.yaml` references `n8n-infisical-identity` and `n8n-infisical-reader`. `infisical-static-secret.yaml` requests a 60-second refresh. Check environment choice and how consumers reload rotated values.
4. Find matching auth and static-secret files under `k8s/backend/`, `k8s-playground/gotify/`, `k8s-omniroute/` and `infrastructure/monitoring/alerting/`. `infrastructure/infisical-operator/values.yaml` scopes RBAC to `infisical`, `gotify`, `omniroute`, `nasat`, `nasat-staging`, `monitoring`, `n8n`, `book-factory` and, in the pending change, `opsdecoded`.

**Local changes prepared on 2026-12-13.** The operator values and playbooks 09 and 10 add `book-factory`. `terraform/infisical/book-factory.tf` declares the project and viewer identity bound to its reader ServiceAccount, plus the Kubernetes identity-reference Secret. Book Factory's production overlay owns the reader, auth and static-secret resources. Those resources request the `prod` environment and target `book-factory-secrets`. The source revision above predates these local changes. The live namespace was absent during inspection.

For an approved rollout on the existing cluster, create the namespace before syncing the operator scope or applying Terraform. Review a Terraform plan separately. Terraform generates `POSTGRES_PASSWORD` for the Book Factory project's `prod` environment. Playbook 10 uses the sensitive output in protected tasks to provision the dedicated database and login through Nasat's existing PostgreSQL pod. It loads the SQL and provisioning script from the sibling Book Factory checkout. The legacy `book-factory-secrets` entry remains in Infisical after Terraform stops managing it. Treat Terraform state and backups as sensitive. Playbook 10 also bootstraps shared infrastructure and auto-applies Terraform. Verify database access and operator sync before deploying workloads.

### OpsDecoded provisioning (pending)

Playbooks 09 and 10 include the namespace. The Argo-managed `infrastructure/infisical-operator/values.yaml` adds only `opsdecoded` to the scoped RBAC list. Verify the namespace exists before reconciling the operator. The Infisical connection, PostgreSQL StatefulSet, MinIO Deployment and monitoring stack are shared.

Playbook 10 validates `OPSDECODED_SECRETS` from the existing ignored `ansible-k3s/kubeconfig/secrets.yaml` under `no_log`. It passes only that map as `TF_VAR_opsdecoded_secrets`. The existing Terraform root uses `terraform/infisical/opsdecoded.tf` to create five production projects, each with one viewer identity bound to its own reader service account and identity reference Secret. The application owns the corresponding InfisicalAuth and InfisicalStaticSecret manifests.

[Controller instructions](../ansible-k3s/opsdecoded/README.md) cover the shared apply, bootstrap scripts and recovery. PostgreSQL and MinIO admin operations run inside the existing containers. The application migration owns the academy tables and grants. The optional backup schedule in `ansible-k3s/playbooks/opsdecoded-backup.yaml` requires a separate backup host.

The existing Prometheus Application picks up `infrastructure/monitoring/alerting/opsdecoded.yaml` in monitoring. Its ServiceMonitor targets the API service in opsdecoded. Grafana loads `infrastructure/monitoring/dashboards-configmaps/opsdecoded.yaml` through its dashboard sidecar. The application continues serving `/metrics`.

**Pending MinIO sidecar change, 2026-12-15.** The `setup-bucket-policy` container in `k8s/minio/minio.yaml` needs headroom for MinIO administrative commands. Its limit changes from 64 MiB to 256 MiB. Reconcile during a storage maintenance window because the single-replica Deployment uses Recreate. The server and PVC are unchanged. Playbook 10 supports `--tags opsdecoded_minio` for a scoped retry after the new pod is ready. The retry reads the effective sidecar cgroup limit and rejects limits at or below 128 MiB before calling MinIO administration commands. See the controller runbook for verification.

## OpsDecoded review and alerts

Reviewed 2026-12-16 against Nasat 12d526b. Pending alert change in `infrastructure/monitoring/alerting/opsdecoded.yaml` requires the production switch for the two-hour empty backlog warning. The OpsDecoded worker alone needs OmniRoute TCP 20128. Use the existing playbook 10 worker map to deliver OMNIROUTE_API_KEY and VALIDATION_MODEL. No client credential was configured at review time.

## Storage, monitoring and recovery

- `infrastructure/longhorn/longhorn-values.yaml` requests default class `longhorn` with one replica. `resources/storageclasses.yaml` also sets one replica for `longhorn-critical`, `longhorn-standard` and `longhorn-bulk`. The Application ignores parameter drift for critical and standard. Verify actual class defaults, PV binding, reclaim policies, disk space and replica placement. A single replica cannot tolerate disk loss.
- `infrastructure/longhorn/resources/recurringjobs.yaml` declares daily backups (retain 7) and weekly snapshots (retain 4) for group `default`. The values file leaves the backup target empty despite the credential reference in `resources/backup-secret.yaml`. Confirm a working independent target, successful jobs and a restore test before counting on recovery.
- Additional claims include Infisical PostgreSQL 5 GiB and Redis 1 GiB on `longhorn`, `k8s-omniroute/pvc.yaml` 8 GiB on `longhorn` and `k8s-playground/gotify/pvc.yaml` 1 GiB with class unspecified.
- `infrastructure/monitoring/prometheus-values.yaml` requests one Prometheus replica (40s scrape, 7d/6GB retention, 10 GiB `local-path`) and Grafana (2 GiB `local-path`). See `dashboards-configmaps/`. Alertmanager is enabled with Telegram routing, worker outage rules and a Watchdog heartbeat to Healthchecks. Confirm target discovery and delivery in operation.
- Memory sizing was updated after a 7-day Prometheus working-set review: Infisical request/limit `1024Mi/1536Mi`, OmniRoute `768Mi/1536Mi`, Prometheus `512Mi/1280Mi`, Grafana `450Mi/1024Mi`, N8n `512Mi/1024Mi`, Book Factory `192Mi/512Mi`, and OpsDecoded Renderer `200Mi/1280Mi`. NASAT PostgreSQL is `96Mi/768Mi`, Infisical PostgreSQL `192Mi/1Gi`, Homepage `192Mi/768Mi`, NASAT Backend `128Mi/512Mi`, API `128Mi/512Mi`, Worker `128Mi/640Mi`, Publisher `96Mi/384Mi`, Gotify `64Mi/512Mi`, and VPA recommender `64Mi/384Mi`. CPU requests were also right-sized earlier where P95 usage was substantially below reservation. Verify P95, peaks and OOM events after Argo CD restarts before further tuning.
- `argocd/loki-stack.yaml` and `infrastructure/monitoring/loki-values.yaml` describe the excluded logging stack. Central log collection is unverified. `infrastructure/vpa/values.yaml` enables only the recommender. `manifests/nasat-vpas.yaml` sets update mode Off for Nasat workloads.

## Integrating an external repository

**Proposed procedure, pending approval.** Reuse K3s, Argo CD, Traefik, monitoring and storage where capacity permits. Evaluate n8n, PostgreSQL and MinIO against the access and recovery conditions above. Keep application resources and release history in the external repository.

1. Confirm ownership, namespace, AppProject source and destination permissions, private Git read access and image pull access. Verify available CPU, memory and disk, DNS, network access and data isolation. Treat repository and registry credentials separately.
2. Resolve secret delivery first. A single Application cannot by itself extend the operator scope or establish Terraform-managed identities. Agree on pre-existing access or separately approve platform prerequisites. Book Factory's namespace, operator permissions and successful secret reconciliation were verified after its first manual sync.
3. Prepare and validate the external Kustomize overlay. For Book Factory the intended revision is `master` and path is `k8s/overlays/production`. Confirm the overlay exists and renders only approved resources. Check namespace ownership, requests, limits, probes, persistent data and rollback.
4. After approval add one file, `argocd/book-factory.yaml`, modeled on `argocd/omniroute.yaml`. Set Application namespace `argocd`, approved project, repository URL, revision, overlay path, destination `https://kubernetes.default.svc` and dedicated namespace. Let Argo CD detect Kustomize by omitting the recursive directory setting. Decide namespace creation, automation and pruning explicitly.
5. Review rendered changes and CI before any approved push. The root can reconcile immediately. After authorized rollout, check Application sync and health, events, ready endpoints, secret sync status, PVC binding, monitoring and a non-publishing smoke test. Review data impact before reverting or removing an Application.

The local change to `argocd/book-factory.yaml` enables automatic sync. Automatic pruning and self-healing are unset. The policy takes effect when the root Application reconciles the change from Nasat's tracked branch.
