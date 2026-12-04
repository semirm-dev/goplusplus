# Created by the shared/ root, only looked up here
data "aws_kms_alias" "openbao_unseal" {
  name = "alias/${var.cluster_name}-openbao-unseal"
}

resource "aws_iam_role" "openbao" {
  name               = "${var.cluster_name}-openbao"
  assume_role_policy = data.aws_iam_policy_document.pod_identity.json
}

# Wrap and unwrap the root key, with this one key only
resource "aws_iam_role_policy" "openbao" {
  name = "unseal"
  role = aws_iam_role.openbao.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["kms:Encrypt", "kms:Decrypt", "kms:DescribeKey"]
      Resource = data.aws_kms_alias.openbao_unseal.target_key_arn
    }]
  })
}

# Pods of service account openbao/openbao get this role. No access key is ever created.
resource "aws_eks_pod_identity_association" "openbao" {
  cluster_name    = aws_eks_cluster.primary.name
  namespace       = "openbao"
  service_account = "openbao"
  role_arn        = aws_iam_role.openbao.arn
}
