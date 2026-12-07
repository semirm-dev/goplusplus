variable "project" {
  description = "The projects' common prefix: <project>-dev and <project>-prod"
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
  description = "Skip what floci-gcp does not implement (Cloud Router/NAT, SSL policy, KMS key IAM). false for real GCP."
  type        = bool
  default     = true
}

variable "deletion_protection" {
  description = "Stops terraform destroy from deleting the cluster. gke-down.sh turns it off first."
  type        = bool
  default     = true
}

# The rest comes from dev.tfvars or prod.tfvars
variable "env" {
  type = string
}

variable "location" {
  description = "Where the control plane runs: a zone for one copy, a region for one in each of three zones"
  type        = string
}

variable "node_zones" {
  description = "One node in each of these zones to start with"
  type        = list(string)
}

variable "machine_type" {
  type = string
}

variable "max_nodes_per_zone" {
  type = number
}

variable "nodes_cidr" {
  type = string
}

variable "pods_cidr" {
  type = string
}

variable "services_cidr" {
  type = string
}

locals {
  project_id = "${var.project}-${var.env}"
}
