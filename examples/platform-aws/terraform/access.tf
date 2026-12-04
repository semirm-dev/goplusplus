data "aws_caller_identity" "current" {}

# Who may assume it is up to IAM in this account. In a company, your SSO role goes here.
resource "aws_iam_role" "engineer" {
  name = "${var.cluster_name}-engineer"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = data.aws_caller_identity.current.account_id }
    }]
  })
}

resource "aws_eks_access_entry" "engineer" {
  cluster_name  = aws_eks_cluster.primary.name
  principal_arn = aws_iam_role.engineer.arn
}

# Read-only, and no Secrets. floci stores this but makes every role an admin.
resource "aws_eks_access_policy_association" "engineer" {
  cluster_name  = aws_eks_cluster.primary.name
  principal_arn = aws_eks_access_entry.engineer.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"

  access_scope {
    type = "cluster"
  }
}

output "engineer_role_arn" {
  value = aws_iam_role.engineer.arn
}
