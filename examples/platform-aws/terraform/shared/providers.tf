terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region     = var.region
  access_key = var.emulator ? "test" : null
  secret_key = var.emulator ? "test" : null

  s3_use_path_style = var.emulator

  endpoints {
    ecr       = var.emulator ? "http://localhost:4566" : null
    ec2       = var.emulator ? "http://localhost:4566" : null
    iam       = var.emulator ? "http://localhost:4566" : null
    kms       = var.emulator ? "http://localhost:4566" : null
    s3        = var.emulator ? "http://localhost:4566" : null
    s3control = var.emulator ? "http://localhost:4566" : null
    sts       = var.emulator ? "http://localhost:4566" : null
  }
}
