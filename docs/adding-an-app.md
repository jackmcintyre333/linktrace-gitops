# Adding an app or platform component

## A platform component (Helm chart)

1. Add `clusters/prod/<name>.yaml`: an Argo CD `Application` with:
   - `chart`, `repoURL` and an **exact** `targetRevision`
   - `valuesObject`
   - a sync wave (-3 for CRD providers, -2 for things that need them, 0 for apps)
2. **Set resource requests and limits.** The node is a 2 GB t4g.small, shared
   with k3s, Argo CD and the app. Check current usage first with
   `sudo k3s kubectl top pods -A`.
3. Make sure the chart publishes **arm64** images.
4. If it needs AWS access, it gets the node's instance role. Add the
   permissions in linktrace-infra (the node role and the workload boundary).
   Don't create access keys.

## An application

1. Keep its manifests in its own repo as a Kustomize `k8s/base`, like
   LinkTrace.
2. Add `apps/<name>/overlays/prod/kustomization.yaml` that points at the base
   with `?ref=vX.Y.Z`, plus prod-only resources.
3. Add `clusters/prod/<name>.yaml` pointing at that overlay, with
   `CreateNamespace=true` and automated prune and selfHeal.
4. Secrets go in SSM under `/linktrace/prod/<name>/*`. Create them in
   linktrace-infra (`modules/secrets`), and reference them with an
   `ExternalSecret` using `ClusterSecretStore` `aws-ssm`.
5. Open a PR. CI renders and validates it, and checks images for arm64.

## Cost check

Every change here runs on the same node, inside a hard $20/month AWS cap.
Anything that needs a load balancer, NAT gateway, managed database or a
bigger instance is blocked by IAM in linktrace-infra on purpose. Discuss it
first.
