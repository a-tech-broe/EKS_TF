variable "name" {
  description = "CodeBuild project name; also the runner label prefix (codebuild-<name>-...)."
  type        = string
}

variable "github_repository_url" {
  description = "HTTPS URL of the GitHub repository the runner serves."
  type        = string
}

variable "github_connection_arn" {
  description = "AVAILABLE CodeConnections connection to GitHub."
  type        = string
}

variable "vpc_id" {
  description = "VPC the runner attaches to."
  type        = string
}

variable "subnet_ids" {
  description = "Private subnets (with NAT egress) for runner ENIs."
  type        = list(string)
}

variable "security_group_id" {
  description = "Security group attached to runner ENIs."
  type        = string
}

variable "log_kms_key_arn" {
  description = "KMS key for the runner's CloudWatch log group."
  type        = string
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
