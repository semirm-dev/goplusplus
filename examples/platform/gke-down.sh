#!/usr/bin/env bash
# Tears down what gke-up.sh created, from examples/platform:
#   PROJECT=your-prefix ./gke-down.sh dev
# kms/ and the state bucket stay.
set -euo pipefail

env=${1:-}
case $env in
  dev|prod) ;;
  *) echo "usage: gke-down.sh dev|prod" >&2; exit 1 ;;
esac
: "${PROJECT:?set PROJECT, the prefix of your two projects}"
cd "$(dirname "$0")"
kubectl() { command kubectl --context "platform-${env}" "$@"; }

# The Gateway's load balancer and the PVCs' disks are created by GKE, not Terraform.
# Delete them while the cluster still runs, or they outlive it and keep costing money.
kubectl -n argocd delete application root --ignore-not-found          # stop it recreating the apps
kubectl -n argocd delete applications --all --timeout=10m --ignore-not-found
kubectl delete gateway -A --all --timeout=10m --ignore-not-found 2> /dev/null || true
kubectl delete pvc -A --all --timeout=10m

# deletion_protection blocks the destroy, so an apply turns it off first
vars=(-var-file="${env}.tfvars" -var "project=${PROJECT}" -var emulator=false -var deletion_protection=false)
(cd terraform && terraform init -reconfigure -input=false \
  -backend-config="bucket=${PROJECT}-${env}-tfstate" -backend-config=prefix=platform > /dev/null \
  && terraform apply -auto-approve "${vars[@]}" \
  && terraform destroy -auto-approve "${vars[@]}")
