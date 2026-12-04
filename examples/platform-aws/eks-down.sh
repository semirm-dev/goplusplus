#!/usr/bin/env bash
# Tears down what eks-up.sh created, from the repo root: ./eks-down.sh
# shared/ and the state bucket stay.
set -euo pipefail

cd "$(dirname "$0")"
kubectl() { command kubectl --context platform-eks "$@"; }

# The Gateway's load balancer and the PVCs' disks are created by controllers in the cluster, not Terraform.
# Delete them while those still run, or they outlive the cluster and keep costing money.
kubectl -n argocd delete application root --ignore-not-found          # stop it recreating the apps
# The Gateway first: the load balancer controller has to be there to delete the load balancer
kubectl -n argocd delete application gateway --timeout=10m --ignore-not-found
kubectl delete gateway -A --all --timeout=10m --ignore-not-found 2> /dev/null || true
kubectl -n gateway wait --for=delete service --all --timeout=10m 2> /dev/null || true
kubectl -n argocd delete applications --all --timeout=10m --ignore-not-found
kubectl delete pvc -A --all --timeout=10m
# The EBS driver deletes the disk a moment after its PVC
until [ -z "$(kubectl get pv -o name)" ]; do sleep 5; done

(cd terraform && terraform destroy -auto-approve \
  -var emulator=false -var "admin_cidr=$(curl -4 -fsS ifconfig.me)/32")
