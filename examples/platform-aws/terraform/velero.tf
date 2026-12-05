# The bucket is in shared/, so destroying the cluster can't take the backups with it
locals {
  velero_bucket_arn = "arn:aws:s3:::${data.aws_caller_identity.current.account_id}-velero-${var.cluster_name}"
}

resource "aws_iam_role" "velero" {
  name               = "${var.cluster_name}-velero"
  assume_role_policy = data.aws_iam_policy_document.pod_identity.json
}

resource "aws_iam_role_policy" "velero" {
  name = "backups"
  role = aws_iam_role.velero.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = local.velero_bucket_arn
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:PutObjectTagging",
          "s3:DeleteObject",
          "s3:AbortMultipartUpload",
          "s3:ListMultipartUploadParts",
        ]
        Resource = "${local.velero_bucket_arn}/*"
      },
    ]
  })
}

resource "aws_eks_pod_identity_association" "velero" {
  cluster_name    = aws_eks_cluster.primary.name
  namespace       = "velero"
  service_account = "velero"
  role_arn        = aws_iam_role.velero.arn
}
