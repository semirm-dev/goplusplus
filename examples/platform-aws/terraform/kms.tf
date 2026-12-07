resource "aws_kms_key" "eks_secrets" {
  description             = "${var.cluster_name} Kubernetes Secrets"
  enable_key_rotation     = true
  deletion_window_in_days = 30 # the longest you can still cancel a deletion
}

resource "aws_kms_alias" "eks_secrets" {
  name          = "alias/${var.cluster_name}-secrets"
  target_key_id = aws_kms_key.eks_secrets.key_id
}
