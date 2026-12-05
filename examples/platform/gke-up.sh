#!/usr/bin/env bash
# GKE dev or prod with every track turned on in gitops/apps/values.yaml, from examples/platform:
#   PROJECT=your-prefix ./gke-up.sh dev
# Needs the state buckets and kms/ from P3. Tear it down the same day with ./gke-down.sh dev.
set -euo pipefail

env=${1:-}
case $env in
  dev) from=main ;;
  prod) from=env/dev ;;
  *) echo "usage: gke-up.sh dev|prod" >&2; exit 1 ;;
esac
: "${PROJECT:?set PROJECT, the prefix of your two projects}"
project_id=${PROJECT}-${env}
cd "$(dirname "$0")"

# dev follows env/dev, prod follows env/prod. The first time a branch is created from the one before
# it; after that it must already contain that one, which is a merged PR: the promotion.
git fetch -q origin
if ! git rev-parse -q --verify "origin/env/${env}" > /dev/null; then
  git push origin "origin/${from}:refs/heads/env/${env}"
elif ! git merge-base --is-ancestor "origin/${from}" "origin/env/${env}"; then
  echo "env/${env} is behind ${from}: merge a PR from ${from} into env/${env} first" >&2
  exit 1
fi

(cd terraform/kms && terraform init -reconfigure -input=false \
  -backend-config="bucket=${project_id}-tfstate" -backend-config=prefix=kms > /dev/null \
  && terraform apply -auto-approve -var "project_id=${project_id}" -var emulator=false)
(cd terraform && terraform init -reconfigure -input=false \
  -backend-config="bucket=${project_id}-tfstate" -backend-config=prefix=platform > /dev/null \
  && terraform apply -auto-approve -var-file="${env}.tfvars" -var "project=${PROJECT}" \
    -var emulator=false -var "admin_cidr=$(curl -s ifconfig.me)/32")

location=$(terraform -chdir=terraform output -raw location)
gcloud container clusters get-credentials platform --location "$location" --project "$project_id"
kubectl config delete-context "platform-${env}" > /dev/null 2>&1 || true   # from the last time
kubectl config rename-context "gke_${project_id}_${location}_platform" "platform-${env}"

helm upgrade --install argocd argo/argo-cd --version 8.5.8 -n argocd --create-namespace \
  -f gitops/platform/argocd/values.yaml -f "gitops/clusters/${env}/argocd.yaml" --wait
kubectl apply -f gitops/projects/project-bootstrap.yaml
kubectl apply -f "gitops/bootstrap/root-${env}.yaml"

# With the secrets track on, the root waits at wave 1 for OpenBao to be initialized
if grep -q '^  secrets: true' gitops/apps/values.yaml; then
  echo "waiting for openbao-0..." >&2
  until kubectl -n openbao get pod openbao-0 > /dev/null 2>&1; do sleep 10; done
  kubectl -n openbao wait pod/openbao-0 --for=jsonpath='{.status.phase}'=Running --timeout=15m
  gitops/platform/openbao/bootstrap.sh "$env"
  kubectl annotate externalsecret -A --all force-sync="$(date +%s)" --overwrite
fi

kubectl -n argocd get applications
