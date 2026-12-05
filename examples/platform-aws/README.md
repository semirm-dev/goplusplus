# Platform on AWS

The finished repo of the AWS version of the `/platform` tutorial, the same platform as [`../platform`](../platform) on EKS.
The scripts and the workflow expect this folder to be the root of its own repo.

- `docker-compose.yaml` -> floci, a local AWS API emulator
- `terraform/` -> a cluster with its own VPC, created and destroyed the same day. `dev.tfvars` has one node, `prod.tfvars` two in two zones
- `terraform/shared/` -> what outlives both: OpenBao's unseal keys, ECR, the CI role, the Velero buckets
- `gitops/` -> what Argo CD syncs, to kind (branch `main`), dev (`env/dev`) and prod (`env/prod`)
- `eks-up.sh`, `eks-down.sh` -> `./eks-up.sh dev` or `prod` with every track, and its teardown

Tested on floci and kind. Not yet run on a real AWS account.

`terraform/load-balancer-policy.json` is the AWS Load Balancer Controller's own policy for v3.7.0, downloaded as is.
