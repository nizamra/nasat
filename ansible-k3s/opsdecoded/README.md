# OpsDecoded controller runbook

Run from the existing Nasat checkout in WSL. Use the same controller inputs, provider credentials and Terraform state as the other applications. Back up the private inputs and state securely before applying. If another Terraform root ever managed these projects, reconcile ownership before proceeding.

## One-time setup

The private `ansible-k3s/kubeconfig/secrets.yaml` contains `OPSDECODED_SECRETS` with api, migration, worker, renderer and publisher maps. On a **new installation only**, run `python3 opsdecoded/init_secrets.py` from `ansible-k3s` with PyYAML installed. It appends the block only when absent. On an established installation restore the original private file from backup. Generating replacements would leave PostgreSQL and MinIO credentials out of sync.

Every component has a separate DATABASE_PASSWORD. The API also receives ADMIN_TOKEN and INTERNAL_API_TOKEN. The API, renderer and publisher have distinct S3_ACCESS_KEY and S3_SECRET_KEY pairs. Keep optional model credentials under worker and publishing credentials under publisher. Never commit the input file, generated tfvars, state or plans.

## Run on the established controller

Check the inventory, active cluster, storage capacity and recovery evidence. Confirm the scoped operator changes have been published and reconciled. The existing Book Factory database scripts must be present in the sibling checkout. Playbook 10 **auto-applies the full Nasat Infisical Terraform root**, runs Book Factory provisioning, configures OpsDecoded data services and refreshes Argo applications. Review any pending shared changes first.

```bash
cd /mnt/c/PHDWork/Abook/nasat/ansible-k3s
ansible-playbook -i inventory.yaml playbooks/10-infisical-bootstrap.yaml --syntax-check
ansible-playbook -i inventory.yaml playbooks/10-infisical-bootstrap.yaml
```

The database task runs inside Nasat PostgreSQL. It rejects unrecognized role ownership, preserves existing passwords and checks all five logins. MinIO setup uses the existing local admin alias inside the setup sidecar. It prepares private versioned buckets for assets, renders, previews and archives. It initializes three dedicated users and policies. Review existing accounts and policies separately before rotation.

## Retry only MinIO after an interrupted run

Use this path only after the original playbook has completed Terraform and the PostgreSQL step. The `setup-bucket-policy` container shares the MinIO pod. The 64 MiB limit killed the account creation command with exit 137 in a local reproduction. At 128 MiB the user lookup was also killed. The updated manifest in `k8s/minio/minio.yaml` gives only the sidecar 256 MiB. The server memory limit stays at 512 MiB.

Reconcile the **Nasat** MinIO Deployment first in an approved maintenance window. Its Recreate strategy interrupts storage access while the replacement pod starts. Check the cluster context and confirm the running pod has the new limit before retrying. A completed rollout alone can still refer to the old revision.

```bash
kubectl --context nasat-k3s -n nasat rollout status deployment/minio --timeout=300s
kubectl --context nasat-k3s -n nasat get pods -l app=minio -o jsonpath='{range .items[*].spec.containers[?(@.name=="setup-bucket-policy")]}{.resources.limits.memory}{"\n"}{end}'
```

From the Nasat Ansible directory in WSL, after the limit reads `256Mi`, retry the input checks, readiness check and MinIO task. The tag skips the shared Terraform apply and PostgreSQL provisioning, along with the later global refresh and summary.

```bash
ansible-playbook -i inventory.yaml playbooks/10-infisical-bootstrap.yaml --tags opsdecoded_minio
```

The retry checks the running sidecar's cgroup limit and stops at 128 MiB or less. A successful rollout status can describe an older revision. The credential task keeps `no_log` enabled. If it reports exit 137, compare `oom_kill` in the sidecar's `/sys/fs/cgroup/memory.events` with the prior count for that same pod. An exec process can be killed without a container restart. A lookup failure stops provisioning unless the server explicitly reports an absent user or policy. Recheck the indicated stage without printing user records or secret values.

## Verify

```bash
kubectl -n opsdecoded get roles,rolebindings
kubectl -n opsdecoded get secrets -o name
kubectl -n opsdecoded get infisicalstaticsecret
kubectl -n monitoring get servicemonitor/opsdecoded prometheusrule/opsdecoded configmap/opsdecoded-dashboard
```

Require five identity references. After reconciling the application reader and sync manifests, require five synchronized Secrets before migration. Verify private bucket access and isolate the application from sibling data. Confirm the release image contains the new grants step. Review the Argo diff before any recovery sync, particularly pruning of the failed Job. DNS and a trusted academy-tls certificate remain prerequisites for Studio.
