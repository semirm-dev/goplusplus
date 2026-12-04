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

# Gives a pod the IAM role its service account is associated with. It goes in before the nodes:
# Cilium needs its role to give the first node pod IPs.
resource "aws_eks_addon" "pod_identity" {
  cluster_name = aws_eks_cluster.primary.name
  addon_name   = "eks-pod-identity-agent"
}

resource "aws_eks_addon" "coredns" {
  cluster_name = aws_eks_cluster.primary.name
  addon_name   = "coredns"

  depends_on = [aws_eks_node_group.workers]
}
