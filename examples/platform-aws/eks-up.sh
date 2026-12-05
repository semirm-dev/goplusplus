#!/usr/bin/env bash
# EKS dev or prod with every track turned on in gitops/apps/values.yaml, from the repo root: ./eks-up.sh dev
# Needs the state bucket and shared/ from P3. Tear it down the same day with ./eks-down.sh dev.
set -euo pipefail

env=${1:-}
case $env in
  dev) from=main ;;
  prod) from=env/dev ;;
  *) echo "usage: eks-up.sh dev|prod" >&2; exit 1 ;;
esac
cd "$(dirname "$0")"
region=eu-central-1
account=$(aws sts get-caller-identity --query Account --output text)
vars=(-var-file="${env}.tfvars" -var emulator=false -var "admin_cidr=$(curl -4 -fsS ifconfig.me)/32")
tf_init() {
  terraform init -reconfigure -input=false -backend-config="bucket=${account}-tfstate" \
    -backend-config="key=$1.tfstate" -backend-config="region=${region}" > /dev/null
}

# dev follows env/dev, prod follows env/prod. The first time a branch is created from the one before
# it; after that it must already contain that one, which is a merged PR: the promotion.
git fetch -q origin
if ! git rev-parse -q --verify "origin/env/${env}" > /dev/null; then
  git push origin "origin/${from}:refs/heads/env/${env}"
elif ! git merge-base --is-ancestor "origin/${from}" "origin/env/${env}"; then
  echo "env/${env} is behind ${from}: merge a PR from ${from} into env/${env} first" >&2
  exit 1
fi

(cd terraform/shared && tf_init shared && terraform apply -auto-approve -var emulator=false)

# The cluster without nodes, then Cilium, then the nodes: they only get Ready with a CNI
cd terraform
tf_init "$env"
terraform apply -auto-approve "${vars[@]}" -target=aws_eks_cluster.primary \
  -target=aws_eks_addon.pod_identity -target=aws_eks_pod_identity_association.cilium \
  -target=aws_iam_role_policy.cilium
endpoint=$(terraform output -raw cluster_endpoint)
cd ..
aws eks update-kubeconfig --name "platform-${env}" --region "$region" --alias "platform-${env}"
kubectl apply --server-side -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.6.3/standard-install.yaml
helm upgrade --install cilium cilium/cilium --version 1.20.5 -n kube-system \
  -f gitops/platform/cilium/values-eks.yaml --set "k8sServiceHost=${endpoint#https://}"
(cd terraform && terraform apply -auto-approve "${vars[@]}")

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
