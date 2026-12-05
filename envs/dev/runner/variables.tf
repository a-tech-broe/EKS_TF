variable "region" {
  description = "AWS region."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Project name, used in resource names and tags."
  type        = string
  default     = "eks-tf"
}

variable "environment" {
  description = "Environment name, used in resource names and tags."
  type        = string
  default     = "dev"
}

variable "state_bucket" {
  description = "S3 bucket holding every layer's state."
  type        = string
  default     = "skybroe-tfstate-694992586025"
}

variable "github_repository_url" {
  description = "HTTPS URL of the GitHub repository the runner serves."
  type        = string
  default     = "https://github.com/a-tech-broe/EKS_TF.git"
}
