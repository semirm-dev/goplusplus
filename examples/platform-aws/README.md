# Platform on AWS

The finished repo of the AWS version of the `/platform` tutorial, the same platform as [`../platform`](../platform) on EKS.
The scripts and the workflow expect this folder to be the root of its own repo.

- `docker-compose.yaml` -> floci, a local AWS API emulator
- `terraform/` -> the cluster, created and destroyed the same day
- `terraform/shared/` -> what outlives it: OpenBao's unseal key, ECR, the CI role, the Velero bucket
- `gitops/` -> what Argo CD syncs, to kind and EKS
- `eks-up.sh`, `eks-down.sh` -> EKS with every track, and its teardown

Tested on floci and kind. Not yet run on a real AWS account.

`terraform/load-balancer-policy.json` is the AWS Load Balancer Controller's own policy for v3.7.0, downloaded as is.
