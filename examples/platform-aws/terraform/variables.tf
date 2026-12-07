variable "region" {
  type    = string
  default = "eu-central-1"
}

variable "emulator" {
  description = "Talk to floci on localhost:4566. false for real AWS."
  type        = bool
  default     = true
}

variable "admin_cidr" {
  description = "Only this CIDR reaches the public API endpoint, e.g. 203.0.113.7/32"
  type        = string

  validation {
    condition     = var.admin_cidr != "0.0.0.0/0"
    error_message = "admin_cidr must not open the API server to the internet, use $(curl -4 -s ifconfig.me)/32."
  }
}

variable "deletion_protection" {
  description = "Stops terraform destroy from deleting the cluster and the flow logs bucket. eks-down.sh turns it off first."
  type        = bool
  default     = true
}

# The rest comes from dev.tfvars or prod.tfvars
variable "cluster_name" {
  type = string
}

variable "vpc_cidr" {
  type = string
}

variable "zones" {
  description = "Zones with nodes and a NAT gateway: one node in each to start with"
  type        = list(string)
}

variable "instance_type" {
  type = string
}

variable "max_nodes_per_zone" {
  type = number
}

variable "log_retention_days" {
  description = "How long the control plane logs and flow logs are kept"
  type        = number
}
