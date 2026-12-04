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

variable "github_repo" {
  description = "owner/name of the repository whose workflow pushes images"
  type        = string
  default     = "YOUR_GITHUB_USER/platform"
}

variable "github_subject" {
  description = "How GitHub's tokens name that repository. T2 looks it up."
  type        = string
  default     = "repo:YOUR_GITHUB_USER/platform"
}
