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
  description = "Environment these roles deploy."
  type        = string
  default     = "dev"
}

variable "github_repository" {
  description = "GitHub repository (owner/name) allowed to assume the roles."
  type        = string
  default     = "a-tech-broe/EKS_TF"
}

variable "deploy_branch" {
  description = "Branch whose pushes trigger deploys."
  type        = string
  default     = "dev"
}

variable "state_bucket" {
  description = "S3 bucket holding Terraform state."
  type        = string
  default     = "skybroe-tfstate-694992586025"
}

variable "state_key_prefix" {
  description = "Prefix inside the state bucket that this project owns (state files and saved plans)."
  type        = string
  default     = "eks/"
}

variable "lock_table" {
  description = "DynamoDB table used for state locking."
  type        = string
  default     = "skybroe-tf-locks"
}
