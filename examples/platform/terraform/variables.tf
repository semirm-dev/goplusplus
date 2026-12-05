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
  description = "Skip what floci-gcp does not implement (Cloud Router/NAT, KMS key IAM). false for real GCP."
  type        = bool
  default     = true
}

variable "admin_cidr" {
  description = "Only this CIDR reaches the API server, e.g. 203.0.113.7/32"
  type        = string

  validation {
    condition     = var.admin_cidr != "0.0.0.0/0"
    error_message = "admin_cidr must not open the API server to the internet, use $(curl -s ifconfig.me)/32."
  }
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

variable "control_plane_cidr" {
  type = string
}

locals {
  project_id = "${var.project}-${var.env}"
}
