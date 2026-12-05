variable "project_id" {
  description = "The prod project: it holds the registry for both environments"
  type        = string
}

variable "region" {
  type    = string
  default = "europe-west3"
}

variable "github_repo" {
  description = "owner/name of the repository whose workflow pushes images"
  type        = string
  default     = "semirm-dev/goplusplus"
}
