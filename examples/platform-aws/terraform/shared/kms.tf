# Own root: applied once, stays when the cluster is destroyed.
# Every new disk in this region is encrypted, whoever creates it
resource "aws_ebs_encryption_by_default" "region" {
  enabled = true
}

# OpenBao unseals itself with this key after a restart. Its backups need it too, so it outlives the cluster.
resource "aws_kms_key" "openbao_unseal" {
  description         = "${var.cluster_name} OpenBao unseal"
  enable_key_rotation = true

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_kms_alias" "openbao_unseal" {
  name          = "alias/${var.cluster_name}-openbao-unseal"
  target_key_id = aws_kms_key.openbao_unseal.key_id
}
