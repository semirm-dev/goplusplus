terraform {
  required_version = ">= 1.10.0" # S3 state locking without DynamoDB

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# null leaves an attribute unset: real endpoints and your AWS login
provider "aws" {
  region     = var.region
  access_key = var.emulator ? "test" : null
  secret_key = var.emulator ? "test" : null

  s3_use_path_style = var.emulator

  # Every service this root calls. A missing one goes to real AWS and fails on the fake key.
  endpoints {
    ec2            = var.emulator ? "http://localhost:4566" : null
    eks            = var.emulator ? "http://localhost:4566" : null
    iam            = var.emulator ? "http://localhost:4566" : null
    kms            = var.emulator ? "http://localhost:4566" : null
    s3             = var.emulator ? "http://localhost:4566" : null
    cloudwatchlogs = var.emulator ? "http://localhost:4566" : null
    sts            = var.emulator ? "http://localhost:4566" : null
  }
}
