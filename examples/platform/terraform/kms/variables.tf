variable "project_id" {
  description = "The environment's project, e.g. floci-dev"
  type        = string
}

variable "region" {
  type    = string
  default = "europe-west3"
}

variable "cluster_name" {
  type    = string
  default = "platform"
}

variable "emulator" {
  description = "floci-gcp does not implement KMS key IAM. false for real GCP."
  type        = bool
  default     = true
}
