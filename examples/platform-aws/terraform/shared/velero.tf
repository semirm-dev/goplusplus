data "aws_caller_identity" "current" {}

# Not in the cluster's region: a backup must outlive the region the cluster runs in
resource "aws_s3_bucket" "velero" {
  for_each = local.clusters

  region = "eu-west-1"
  bucket = "${data.aws_caller_identity.current.account_id}-velero-${each.key}"
}

resource "aws_s3_bucket_public_access_block" "velero" {
  for_each = aws_s3_bucket.velero

  region = each.value.region
  bucket = each.value.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Velero must delete expired backups, so versioning is what survives a deletion
resource "aws_s3_bucket_versioning" "velero" {
  for_each = aws_s3_bucket.velero

  region = each.value.region
  bucket = each.value.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "velero" {
  for_each = aws_s3_bucket.velero

  region = each.value.region
  bucket = each.value.id

  rule {
    id     = "expire-deleted-backups"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  depends_on = [aws_s3_bucket_versioning.velero]
}

# For the restore test on kind: reads prod's backups, writes only the logs of its own restores.
# Assumed for an hour, so no access key is ever created.
resource "aws_iam_role" "restore_test" {
  name = "velero-restore-test"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = data.aws_caller_identity.current.account_id }
    }]
  })
}

resource "aws_iam_role_policy" "restore_test" {
  name = "read-backups"
  role = aws_iam_role.restore_test.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "s3:ListBucket"
        Resource = aws_s3_bucket.velero["platform-prod"].arn
      },
      {
        Effect   = "Allow"
        Action   = "s3:GetObject"
        Resource = "${aws_s3_bucket.velero["platform-prod"].arn}/*"
      },
      {
        Effect   = "Allow"
        Action   = "s3:PutObject"
        Resource = "${aws_s3_bucket.velero["platform-prod"].arn}/restores/*"
      },
    ]
  })
}
