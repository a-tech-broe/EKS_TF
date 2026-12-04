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

variable "api_allowed_cidrs" {
  description = "Initial CIDRs allowed to reach the public EKS API endpoint. Stored in SSM; later edits are made in SSM directly."
  type        = list(string)

  validation {
    condition     = length(var.api_allowed_cidrs) > 0 && alltrue([for c in var.api_allowed_cidrs : can(cidrnetmask(c)) && c != "0.0.0.0/0"])
    error_message = "Provide at least one valid IPv4 CIDR, and not 0.0.0.0/0."
  }
}

variable "cluster_admin_arns" {
  description = "Initial IAM ARNs that get cluster-admin. Stored in SSM; later edits are made in SSM directly."
  type        = list(string)

  validation {
    condition     = length(var.cluster_admin_arns) > 0
    error_message = "Provide at least one cluster admin, or nobody but CI can reach the cluster."
  }
}
