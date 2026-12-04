# Kyverno reads signatures and attestations from ECR to verify images.
# Without a role of its own it gets none, and every api pod fails on Enforce.
resource "aws_iam_role" "kyverno" {
  name               = "${var.cluster_name}-kyverno"
  assume_role_policy = data.aws_iam_policy_document.pod_identity.json
}

resource "aws_iam_role_policy" "kyverno" {
  name = "read-apps"
  role = aws_iam_role.kyverno.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # the login itself can't be limited to one repository
        Effect   = "Allow"
        Action   = "ecr:GetAuthorizationToken"
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
        Resource = "arn:aws:ecr:${var.region}:${data.aws_caller_identity.current.account_id}:repository/apps/*"
      },
    ]
  })
}

resource "aws_eks_pod_identity_association" "kyverno" {
  cluster_name    = aws_eks_cluster.primary.name
  namespace       = "kyverno"
  service_account = "kyverno-admission-controller"
  role_arn        = aws_iam_role.kyverno.arn
}
