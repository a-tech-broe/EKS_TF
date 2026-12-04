variable "region" {
  description = "AWS region."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Project name; must match envs/<env>."
  type        = string
  default     = "eks-tf"
}

variable "environment" {
  description = "Environment whose VPC the runner joins."
  type        = string
  default     = "dev"
}

variable "github_repository_url" {
  description = "HTTPS URL of the GitHub repository the runner serves."
  type        = string
  default     = "https://github.com/a-tech-broe/EKS_TF.git"
}

variable "state_bucket" {
  description = "S3 bucket holding Terraform state (to read the environment's outputs)."
  type        = string
  default     = "skybroe-tfstate-694992586025"
}

variable "github_connection_authorized" {
  description = <<-EOT
    Set to true after you finish the GitHub handshake for the CodeConnections connection in the
    AWS console (Developer Tools > Settings > Connections). The CodeBuild project and webhook
    can only be created once the connection is AVAILABLE.
  EOT
  type        = bool
  default     = false
}

variable "compute_type" {
  description = "CodeBuild compute size for runner jobs."
  type        = string
  default     = "BUILD_GENERAL1_MEDIUM"
}

variable "concurrent_build_limit" {
  description = "Maximum runner jobs at once."
  type        = number
  default     = 3
}
