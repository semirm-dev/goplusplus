# bucket, key and region come from -backend-config
terraform {
  backend "s3" {
    use_lockfile = true
  }
}
