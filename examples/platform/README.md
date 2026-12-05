# platform

The working code behind the V3 series: a production-like platform on GKE, with CI/CD and GitOps.
Two environments: dev has one node, prod has two in two zones. A change goes from kind to dev to prod.
Everything runs locally first, on floci-gcp (Terraform) and kind (the in-cluster stack).

- `terraform/` -> VPC, node identity, private GKE cluster, OpenBao identity, Velero bucket. `dev.tfvars` and
  `prod.tfvars` are what differs, and each environment has its own project and state
- `terraform/kms/` -> the secrets key and OpenBao's unseal key, a separate root that is applied once per project and never destroyed
- `terraform/shared/` -> the registry and the CI identity, applied once, in the prod project
- `docker-compose.yaml` -> floci-gcp, a local GCP API emulator
- `gitops/` -> what Argo CD syncs, from `examples/platform/gitops` in this repo:
  - `bootstrap/root-<env>.yaml` -> the root Application, one per cluster
  - `apps/` -> the app-of-apps, a Helm chart with one Application per tool in `templates/`
    and `values-kind.yaml` / `values-dev.yaml` / `values-prod.yaml` setting `env`
  - `projects/` -> the AppProjects, synced at wave -1. `default` is locked down, root runs in `bootstrap`
  - `platform/<tool>/` -> values and manifests per tool
  - `clusters/<env>/` -> per-cluster values, the Gateway and its certificate, for `kind`, `dev` and `prod`
  - `workloads/api/` -> kustomize base and `overlays/<env>`. `overlays/gke` is what dev and prod share, the image digest included
- `app/` -> the `api` service and its Dockerfile, built by `.github/workflows/platform-api.yaml`
  at the repo root

Everything lives in one repo, `semirm-dev/goplusplus`. Argo CD points at it with
`basePath: examples/platform/gitops` (`gitops/apps/values.yaml`), and the root apps hard-code
`path: examples/platform/gitops/apps`. kind follows `main`, dev follows
`env/dev` and prod follows `env/prod`. Promoting is a PR from `main` into `env/dev`, then one from
`env/dev` into `env/prod`, always with a merge commit.

CI on `main` builds `examples/platform/app` once, scans it with Trivy, tests that same image on kind,
then pushes and signs it and opens a PR against `env/dev` (branch `deploy/api-dev`, default
`GITHUB_TOKEN`) that bumps the digest in `gitops/workloads/api/overlays/gke`. Merging it is the
deploy to dev, and the next PR from `env/dev` into `env/prod` takes the same digest to prod. Turn on "Allow GitHub Actions to create and approve pull requests" in the repo settings for
that step to work. A PR opened with `GITHUB_TOKEN` runs no workflows; use a PAT or GitHub App token
if deploy PRs need checks.
Only that workflow can get a GCP token (`terraform/shared/ci-identity.tf`) or sign an image Kyverno
accepts (`gitops/platform/kyverno-policies/verify-images.yaml`).

In a team you'd usually split the GitOps tree into its own repo: separate access and review,
and app commits don't wake Argo CD. One repo keeps this example readable in one place.

## Before you start

Tools: Docker, Terraform >= 1.5, kubectl, helm, kind, jq, the gcloud CLI, and the `cilium`,
`hubble`, `argocd`, `velero` and `cosign` CLIs. Give Docker room: the whole platform on a 3-node
kind cluster is heavy, plan for about 6 CPUs and 12 GB of memory.

Accounts. On kind any value works for everything but Cloudflare:
- a domain on Cloudflare and an API token for it (`Zone:DNS:Edit`, `Zone:Zone:Read`)
- two Slack incoming webhooks, for Falco and Alertmanager
- a Grafana admin user and password of your choice
- two GCP projects with billing on, `<prefix>-dev` and `<prefix>-prod`, from P4
- two GitHub OAuth apps for Argo CD, with the callbacks `https://argocd.dev.<your domain>/api/dex/callback`
  and `https://argocd.<your domain>/api/dex/callback`. `bootstrap.sh` asks for their client ID and secret

Fill in the domain, the GCP projects and the GitHub org, then commit and push: Argo CD and CI read
from GitHub, not from your checkout.
```bash
cd examples/platform
export DOMAIN=yourdomain.dev PROJECT=your-prefix
grep -rl 'example\.com' gitops | xargs sed -i "s/example\.com/$DOMAIN/g"
for env in dev prod; do
  sed -i "s/PROJECT_ID/$PROJECT-$env/g" gitops/clusters/$env/{openbao,kyverno,velero}.yaml
done
# and the GitHub org in gitops/platform/argocd/values.yaml
```

## Steps

One step per post, in order, all from `examples/platform`. Argo CD installs a track only when
its switch in `gitops/apps/values.yaml` is on, and each switch is turned on by the step that
introduces it: edit, commit, push, and Argo CD syncs it. GKE steps bring a cluster up with
`./gke-up.sh dev` or `./gke-up.sh prod` and take it down with `./gke-down.sh` the same day. Both need
`PROJECT` exported.

**P1** floci-gcp: `docker compose up -d`, then `docker compose ps`.

**P2** the network, with local state on floci:
```bash
cd terraform
echo 'terraform { backend "local" {} }' | tee backend_override.tf kms/backend_override.tf
for env in dev prod; do
  terraform init -reconfigure -backend-config=path=$env.tfstate
  terraform apply -var-file=$env.tfvars -var project=floci -var admin_cidr=$(curl -s ifconfig.me)/32 \
    -target=google_compute_subnetwork.gke_subnet
done
```

**P3** the keys, still in `terraform/`:
```bash
for env in dev prod; do
  (cd kms && terraform init -reconfigure -backend-config=path=$env.tfstate && terraform apply -var project_id=floci-$env)
done
```

**P4** both clusters on floci, then on real GKE, then gone. `gke-up.sh` and `gke-down.sh` run the GKE part
from S3 on:
```bash
for env in dev prod; do
  terraform init -reconfigure -backend-config=path=$env.tfstate
  terraform apply -var-file=$env.tfvars -var project=floci -var admin_cidr=$(curl -s ifconfig.me)/32 \
    -target=google_container_node_pool.workers
done
gcloud auth login && gcloud auth application-default login   # a fresh shell, no floci overrides
rm backend_override.tf kms/backend_override.tf
for env in dev prod; do
  project=$PROJECT-$env
  gcloud storage buckets create gs://$project-tfstate --project $project --location=europe-west3 --uniform-bucket-level-access
  gcloud storage buckets update gs://$project-tfstate --versioning
  (cd kms && terraform init -reconfigure -backend-config=bucket=$project-tfstate -backend-config=prefix=kms \
    && terraform apply -var project_id=$project -var emulator=false)
  terraform init -reconfigure -backend-config=bucket=$project-tfstate -backend-config=prefix=platform
  terraform apply -var-file=$env.tfvars -var project=$PROJECT -var emulator=false -var admin_cidr=$(curl -s ifconfig.me)/32
  gcloud container clusters get-credentials platform --location $(terraform output -raw location) --project $project
  kubectl get nodes -o wide
  terraform destroy -var-file=$env.tfvars -var project=$PROJECT -var emulator=false -var admin_cidr=$(curl -s ifconfig.me)/32
done
cd .. && docker compose down -v
```
`kms/` and the state buckets stay for the rest of the tutorial.

**Q1** kind with Cilium:
```bash
helm repo add cilium https://helm.cilium.io && helm repo add argo https://argoproj.github.io/argo-helm
kind create cluster --config gitops/clusters/kind/kind.yaml
kubectl apply -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.3.0/standard-install.yaml
kubectl apply -f https://raw.githubusercontent.com/kubernetes-sigs/gateway-api/v1.3.0/config/crd/experimental/gateway.networking.k8s.io_tlsroutes.yaml
helm upgrade --install cilium cilium/cilium --version 1.18.2 -n kube-system -f gitops/platform/cilium/values.yaml
kubectl apply -f gitops/platform/cilium/lb-pool.yaml -f gitops/platform/cilium/l2-policy.yaml
cilium status --wait
```

**Q2** the Gateway and the api, by hand for now. Argo CD takes them over in R1.
```bash
# the api overlay has a ServiceMonitor and a PrometheusRule; monitoring comes in V1
kubectl apply --server-side \
  -f https://raw.githubusercontent.com/prometheus-operator/prometheus-operator/v0.85.0/example/prometheus-operator-crd/monitoring.coreos.com_servicemonitors.yaml \
  -f https://raw.githubusercontent.com/prometheus-operator/prometheus-operator/v0.85.0/example/prometheus-operator-crd/monitoring.coreos.com_prometheusrules.yaml
kubectl create namespace gateway && kubectl create namespace api
kubectl label namespace api public-gateway=true
docker build -t api:dev app && kind load docker-image api:dev --name platform
kubectl apply -f gitops/clusters/kind/gateway.yaml
kubectl apply -k gitops/workloads/api/overlays/kind
kubectl -n gateway get gateway public   # the address from the pool
docker run --rm --network kind curlimages/curl -s -H "Host: api.$DOMAIN" http://<address>/v1/hello
```

**Q3** the NetworkPolicies came with the overlay. Watch what they drop:
`cilium hubble port-forward &` and `hubble observe --namespace api --verdict DROPPED`.

**R1** Argo CD. Turn on `gateway` and `api` in `gitops/apps/values.yaml`, commit, push, then:
```bash
helm upgrade --install argocd argo/argo-cd --version 8.5.8 -n argocd --create-namespace \
  -f gitops/platform/argocd/values.yaml -f gitops/clusters/kind/argocd.yaml
kubectl apply -f gitops/projects/project-bootstrap.yaml
kubectl apply -f gitops/bootstrap/root-kind.yaml
kubectl -n argocd get applications   # root, argocd, projects, gateway, api: Synced, Healthy
```
Log in as admin: the password is in Secret `argocd-initial-admin-secret`, then
`kubectl -n argocd port-forward svc/argocd-server 8080:443`.

**R2** `kubectl -n argocd get applications -o custom-columns=NAME:.metadata.name,WAVE:.metadata.annotations.argocd\.argoproj\.io/sync-wave`.

**R3** what dev and prod would get: `helm template root gitops/apps -f gitops/apps/values-dev.yaml`, and the same
with `values-prod.yaml`.

**S1** secrets. Turn on `secrets`, commit, push. It brings cert-manager too: OpenBao's TLS
certificate comes from it. When `openbao-0` is Running but not Ready:
```bash
gitops/platform/openbao/bootstrap.sh kind   # prints the unseal keys once: keep them
kubectl annotate externalsecret -A --all force-sync=$(date +%s) --overwrite
kubectl get externalsecret -A               # SecretSynced
```
On kind every restart of `openbao-0` seals it again:
`kubectl -n openbao exec -it openbao-0 -- bao operator unseal`, with 3 of the 5 keys.

**S2** the certificate came with S1: `kubectl -n gateway get certificate` shows `READY=True` from
the staging issuer. Switch `issuerRef.name` in `gitops/clusters/kind/certificate.yaml` to
`letsencrypt-prod`, push, then
`docker run --rm --network kind curlimages/curl -s --resolve api.$DOMAIN:443:<address> https://api.$DOMAIN/v1/hello`.

**S3** external-dns, on dev. Turn on `dns`, commit, push, then `./gke-up.sh dev`. It asks for the same
secrets as S1. `dig +short api.dev.$DOMAIN @1.1.1.1` returns the Gateway's IP in a minute or two. The api itself
has no image on GKE until T4. Then `./gke-down.sh dev`.

**T1** CI runs on GitHub. Push a change under `app/`: `test`, `build` and `e2e` go green.

**T2** the registry and the CI identity, without GKE, from `terraform/shared/`:
```bash
terraform init -backend-config=bucket=$PROJECT-prod-tfstate -backend-config=prefix=shared
terraform apply -var project_id=$PROJECT-prod
terraform output -raw wif_provider        # repo variable WIF_PROVIDER
terraform output -raw ci_service_account  # repo variable CI_SERVICE_ACCOUNT
```
Add both, and `GCP_PROJECT_ID` (`$PROJECT-prod`), under Settings -> Secrets and variables -> Actions -> Variables.
Push a change under `app/`: `push` goes green.

**T3** the same run signs it. Check from your laptop:
```bash
cosign verify europe-west3-docker.pkg.dev/$PROJECT-prod/apps/api@<digest> \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity https://github.com/semirm-dev/goplusplus/.github/workflows/platform-api.yaml@refs/heads/main
```

**T4** turn on "Allow GitHub Actions to create and approve pull requests" in the repo settings
and push a change under `app/` again: `deliver` opens a PR against `env/dev`. Merging it is the
deploy to dev. `gke-up.sh dev` stops if `env/dev` is behind `main`, and `gke-up.sh prod` if `env/prod` is
behind `env/dev`: promote with a PR and a merge commit.

**U1** Kyverno. Turn on `guardrails`, commit, push. `kubectl get policyreport -A`: fix what fails
before you switch any policy to `Enforce`.

**U2** signatures are checked on GKE only, kind runs the unsigned `api:dev`. Promote `main` into
`env/dev`, then `./gke-up.sh dev`, `kubectl -n api get policyreport` (the api passes
`verify-api-images`), and `./gke-down.sh dev`.

**U3** runtime. Turn on `runtime`, commit, push.
`kubectl get vulnerabilityreports -A` fills in within minutes. Start a shell in `api`,
`kubectl -n api run shell --rm -it --image=busybox -- sh`, and Falco posts to Slack.

**V1** observability. Turn on `observability`, commit, push.
`kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80` and log in with
the Grafana user from S1. The api target is up under Status -> Targets in Prometheus.

**V2** scaling. On kind HPA needs metrics-server:
```bash
helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server
helm upgrade --install metrics-server metrics-server/metrics-server -n kube-system --set args={--kubelet-insecure-tls}
kubectl -n api get hpa   # a percentage, not <unknown>
```
Node scaling and losing a zone need prod: promote twice, `./gke-up.sh prod`, load the api until a node joins
(`kubectl get nodes -w`), drain one zone while you call the api, `./gke-down.sh prod`.

**V3** backups, on prod. Turn on `backups`, commit, push, promote twice, then:
```bash
./gke-up.sh prod
velero backup create --from-schedule daily --wait
gitops/platform/velero/restore-drill.sh   # restores into a fresh kind cluster
./gke-down.sh prod
kind delete cluster --name restore-drill
```

Done: `kind delete cluster --name platform`. `kms/`, `shared/` and the state buckets are all that's left on GCP.

## Posts

| Post | Files |
| :--- | :--- |
| P1 | `docker-compose.yaml`, `terraform/providers.tf`, `terraform/variables.tf`, `terraform/*.tfvars` |
| P2 | `terraform/network.tf` |
| P3 | `terraform/kms/`, `terraform/iam.tf` |
| P4 | `terraform/backend.tf`, `terraform/cluster.tf` |
| Q1 | `gitops/clusters/kind/kind.yaml`, `gitops/platform/cilium/values.yaml` |
| Q2 | `gitops/platform/cilium/lb-pool.yaml`, `gitops/platform/cilium/l2-policy.yaml`, `gitops/clusters/kind/gateway.yaml`, `gitops/workloads/api/base/httproute.yaml`, `gitops/workloads/api/overlays/gke/healthcheckpolicy.yaml` |
| Q3 | `gitops/workloads/api/base/networkpolicy.yaml`, `gitops/workloads/api/overlays/*/allow-from-gateway.yaml` |
| R1 | `gitops/bootstrap/root-kind.yaml`, `gitops/apps/values.yaml`, `gitops/apps/templates/argocd.yaml`, `gitops/platform/argocd/`, `gitops/projects/` |
| R2 | `gitops/apps/templates/cert-manager.yaml`, `gitops/apps/templates/cert-manager-config.yaml`, `gitops/apps/templates/projects.yaml`, `gitops/platform/argocd/values.yaml` |
| R3 | `gitops/bootstrap/root-dev.yaml`, `gitops/bootstrap/root-prod.yaml`, `gitops/apps/values-*.yaml`, `gitops/apps/templates/cert-manager.yaml`, `gitops/apps/templates/velero.yaml`, `gitops/apps/templates/api.yaml`, `gitops/clusters/` |
| S1 | `terraform/openbao.tf`, `gitops/platform/openbao/`, `gitops/clusters/*/openbao.yaml`, `gitops/platform/cert-manager/internal-ca.yaml`, `gitops/platform/external-secrets/cluster-secret-store.yaml`, `gitops/platform/cert-manager/cloudflare-token.yaml` |
| S2 | `gitops/platform/cert-manager/cluster-issuers.yaml`, `gitops/clusters/*/certificate.yaml`, `gitops/clusters/*/gateway.yaml` |
| S3 | `gitops/platform/external-dns/values.yaml`, `gitops/clusters/*/external-dns.yaml`, `gitops/workloads/api/base/httproute.yaml` |
| T1 | `app/Dockerfile`, `.github/workflows/platform-api.yaml` (`secrets`, `test`, `build`, `e2e`) |
| T2 | `terraform/shared/`, `.github/workflows/platform-api.yaml` (`push`) |
| T3 | `.github/workflows/platform-api.yaml` (`build` for Trivy, `sign`) |
| T4 | `.github/workflows/platform-api.yaml` (`deliver`), `gitops/workloads/api/overlays/gke/kustomization.yaml` |
| U1 | `gitops/platform/kyverno/values.yaml`, `gitops/platform/kyverno-policies/pod-security.yaml`, `gitops/platform/kyverno-policies/images-and-resources.yaml` |
| U2 | `gitops/platform/kyverno-policies/verify-images.yaml`, `terraform/kyverno.tf` |
| U3 | `gitops/platform/trivy-operator/values.yaml`, `gitops/platform/falco/values.yaml` |
| V1 | `gitops/platform/kube-prometheus-stack/`, `gitops/platform/loki/values.yaml`, `gitops/platform/alloy/values.yaml`, `gitops/workloads/api/base/servicemonitor.yaml`, `gitops/workloads/api/base/prometheusrule.yaml` |
| V2 | `gitops/workloads/api/base/deployment-resources.yaml`, `gitops/workloads/api/base/hpa.yaml`, `gitops/workloads/api/base/pdb.yaml`, `gitops/workloads/api/base/deployment.yaml`, `terraform/node_pool.tf` |
| V3 | `terraform/velero.tf`, `gitops/platform/velero/`, `gitops/clusters/*/velero.yaml` |

The same platform on EKS is in [`../platform-aws`](../platform-aws).
