variable "region" {
  type    = string
  default = "eu-central-1"
}

variable "cluster_name" {
  type    = string
  default = "platform"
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
