# Who may assume a pod's role: EKS Pod Identity, for pods of this account's clusters.
# Every role a pod uses starts from this.
data "aws_iam_policy_document" "pod_identity" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]

    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
  }
}

# The default version of an add-on for the cluster's Kubernetes version. Without it an add-on
# stays on the version it was installed with, also after the cluster is upgraded.
data "aws_eks_addon_version" "default" {
  for_each = toset(["eks-pod-identity-agent", "coredns"])

  addon_name         = each.key
  kubernetes_version = aws_eks_cluster.primary.version
}

# Gives a pod the IAM role its service account is associated with. It goes in before the nodes:
# Cilium needs its role to give the first node pod IPs.
resource "aws_eks_addon" "pod_identity" {
  cluster_name                = aws_eks_cluster.primary.name
  addon_name                  = "eks-pod-identity-agent"
  addon_version               = data.aws_eks_addon_version.default["eks-pod-identity-agent"].version
  resolve_conflicts_on_update = "OVERWRITE"
}

resource "aws_eks_addon" "coredns" {
  cluster_name                = aws_eks_cluster.primary.name
  addon_name                  = "coredns"
  addon_version               = data.aws_eks_addon_version.default["coredns"].version
  resolve_conflicts_on_update = "OVERWRITE"

  depends_on = [aws_eks_node_group.workers]
}
