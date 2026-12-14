# linktrace-gitops

What runs in production. Argo CD on the LinkTrace k3s node watches `main` of
this repo and keeps the cluster matching it. Merging to `main` **is** the
deploy.

| Repo | Role |
|---|---|
| [LinkTrace](https://github.com/jackmcintyre333/LinkTrace) | App code, `k8s/base` manifests, images, releases |
| [linktrace-infra](https://github.com/jackmcintyre333/linktrace-infra) | AWS (Terraform) and the node (Ansible); installs Argo CD and points it here |
| **linktrace-gitops** (this repo) | Which release runs, plus everything prod-only around it |

## Layout

```
clusters/prod/            Argo CD Applications (app-of-apps). Ansible creates the
                          root Application that points at this folder.
  external-secrets.yaml   wave -3  External Secrets Operator (Helm)
  platform.yaml           wave -2  -> platform/
  fluent-bit.yaml         wave -2  container logs -> CloudWatch (Helm)
  linktrace.yaml          wave  0  -> apps/linktrace/overlays/prod
platform/                 ClusterSecretStore "aws-ssm" (SSM Parameter Store, us-east-2)
apps/linktrace/overlays/prod/
  kustomization.yaml      LinkTrace k8s/base pinned to a release tag + image tags/digests
  external-secrets.yaml   api-secrets, postgres-credentials  <- /linktrace/prod/*
  postgres.yaml           Postgres 16 on hostPath /data/postgres (persistent EBS volume)
  redis.yaml              Redis (no persistence) + NetworkPolicy
  pg-backup.yaml          daily pg_dump -> s3://linktrace-backups-831665361266/postgres/
  pg-restore-test.yaml    suspended template for the infra restore-test workflow
  health-check.yaml       every 5 min: {"type":"health_check","ok":...} for CloudWatch
components/cloudflared/   Phase 2: Cloudflare Tunnel connector (off by default)
```

Sync order inside the app follows Argo CD waves:
1. Wave -2: secrets, Postgres and Redis.
2. Wave -1: the `migrate` Job from the base.
3. Wave 0: api, frontend and the CronJobs.

A failed migration stops the sync, and the previous pods keep serving.

Nothing secret is stored here. Secrets live in AWS SSM Parameter Store and are
synced by External Secrets Operator.

## Releasing a new app version

You don't edit this repo by hand for releases:

1. A release on LinkTrace `main` creates `vX.Y.Z`.
2. Its `promote` job pauses for your approval in the `prod` environment, then
   opens the PR **`chore(release): deploy linktrace vX.Y.Z`** here. That PR
   changes `?ref=vX.Y.Z` on the base and sets `newTag` and `digest` on both
   images.
3. This repo's CI checks the PR:
   - every kustomization renders
   - kubeconform validates it
   - every image exists with a `linux/arm64` variant
4. **Merge the PR.** Argo CD syncs within about 3 minutes.

### Rolling back

Revert the release PR and merge the revert. Argo CD returns to the previous
version.

Migrations aren't reversed by a rollback. Ship a `fix:` release with a
downgrade migration if a schema change has to be undone.

## Checking on it

There's no SSH and no Argo CD UI exposed. Use AWS Session Manager:

```bash
aws ssm start-session --target <instance-id>        # instance: EC2 console, tag Name=linktrace-node
sudo k3s kubectl -n argocd get applications          # Synced / Healthy?
sudo k3s kubectl -n argocd describe application linktrace
sudo k3s kubectl -n linktrace get pods,jobs
sudo k3s kubectl -n linktrace logs job/migrate
```

Common problems:

| Symptom | Likely cause |
|---|---|
| `linktrace` OutOfSync, `ComparisonError` fetching `github.com/.../LinkTrace//k8s/base` | The `?ref=` tag doesn't exist. Check the LinkTrace release. |
| `api-secrets` not created; ExternalSecret `SecretSyncedError` | The SSM parameter is missing, or the node role can't read it. See the infra README. |
| Pods `CrashLoopBackOff` with `exec format error` | The image has no arm64 variant. The `images` CI job should have caught this. |
| `migrate` Job failed | `kubectl -n linktrace logs job/migrate`. Fix forward with a new release. |
| Everything gone at 01:00–07:00 New York time | Expected. The node scales to zero overnight to save money. |

Logs are in CloudWatch Logs under `/linktrace/prod/containers`.

## Phase 2: public URL through Cloudflare Tunnel

1. In linktrace-infra, set `domain` and `cloudflare_account_id`, then
   plan → apply. This creates the tunnel and DNS record, and writes the
   tunnel token to SSM.
2. Here, in `apps/linktrace/overlays/prod/kustomization.yaml`:
   - uncomment the `components:` block (`../../../../components/cloudflared`)
   - set `APP_BASE_URL` and `CORS_ORIGINS` to `https://<domain>`
3. Open a PR (`feat: expose linktrace through cloudflare tunnel`) and merge it.

## CI and branch rules

| Job | Runs | Checks |
|---|---|---|
| `lint` | PRs, main | Conventional commits and PR title, yamllint, actionlint |
| `validate` | PRs, main | Kustomize build of every overlay (plus Phase 2), kubeconform `-strict` with CRD schemas |
| `images` | PRs, main | Each prod image exists and has `linux/arm64` |
| `release` | main only | Tags `vX.Y.Z` from Conventional Commits (`scripts/next_version.sh`) |

Required status checks on `main`: **`lint`**, **`validate`** and **`images`**.
To add another app, see [docs/adding-an-app.md](docs/adding-an-app.md).
