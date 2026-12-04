variable "region" {
  description = "AWS region."
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Environment name, used in resource names and tags."
  type        = string
  default     = "dev"
}

variable "project" {
  description = "Project name, used in resource names and tags."
  type        = string
  default     = "eks-tf"
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version."
  type        = string
  default     = "1.37"
}

variable "vpc_cidr" {
  description = "VPC IPv4 CIDR."
  type        = string
  default     = "10.10.0.0/16"
}

variable "endpoint_public_access_cidrs" {
  description = "CIDRs allowed to reach the public Kubernetes API endpoint (your IP/VPN/CI). Set in terraform.tfvars."
  type        = list(string)
}

variable "cluster_admin_principal_arns" {
  description = "IAM role/user ARNs that get cluster-admin through EKS access entries."
  type        = list(string)
  default     = []
}
