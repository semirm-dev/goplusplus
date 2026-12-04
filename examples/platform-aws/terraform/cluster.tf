# EKS would create this log group itself, without an end date, and leave it behind
resource "aws_cloudwatch_log_group" "cluster" {
  name              = "/aws/eks/${var.cluster_name}/cluster"
  retention_in_days = 7 # 90 or more for a cluster you keep
}

resource "aws_eks_cluster" "primary" {
  name     = var.cluster_name
  role_arn = aws_iam_role.cluster.arn
  version  = "1.36"

  # No aws-node and no kube-proxy: Cilium does both jobs, and it goes in before the first node
  bootstrap_self_managed_addons = false

  deletion_protection       = false # true for a cluster you keep
  enabled_cluster_log_types = ["api", "audit", "authenticator"]

  # Upgrade when standard support ends, instead of paying for extended support
  upgrade_policy {
    support_type = "STANDARD"
  }

  # IAM decides who gets in, through access entries. No aws-auth ConfigMap.
  access_config {
    authentication_mode                         = "API"
    bootstrap_cluster_creator_admin_permissions = true
  }

  vpc_config {
    subnet_ids              = [for subnet in aws_subnet.private : subnet.id]
    endpoint_private_access = true # nodes reach the API server inside the VPC
    endpoint_public_access  = true
    public_access_cidrs     = [var.admin_cidr]
  }

  kubernetes_network_config {
    service_ipv4_cidr = "172.20.0.0/16" # outside the VPC's 10.0.0.0/16
  }

  encryption_config {
    resources = ["secrets"]

    provider {
      key_arn = aws_kms_key.eks_secrets.arn
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.cluster,
    aws_iam_role_policy.cluster_kms,
    aws_cloudwatch_log_group.cluster,
  ]
}

output "cluster_endpoint" {
  value = aws_eks_cluster.primary.endpoint
}
