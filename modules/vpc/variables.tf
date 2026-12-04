variable "name" {
  description = "Name prefix for the VPC and its resources."
  type        = string
}

variable "cluster_name" {
  description = "EKS cluster name, used to tag subnets for load balancer discovery."
  type        = string
}

variable "cidr" {
  description = "IPv4 CIDR block for the VPC. A /16 leaves room for pod IPs from the VPC CNI."
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(cidrnetmask(var.cidr))
    error_message = "cidr must be a valid IPv4 CIDR block."
  }
}

variable "availability_zones" {
  description = <<-EOT
    Availability zone names to use, e.g. ["us-east-1a", "us-east-1b", "us-east-1c"]. Listed
    explicitly so subnets never shift when AWS adds a zone to the region.
  EOT
  type        = list(string)

  validation {
    condition     = length(var.availability_zones) >= 2 && length(var.availability_zones) <= 4
    error_message = "Use 2 to 4 availability zones (EKS requires at least 2)."
  }
}

variable "single_nat_gateway" {
  description = "Use one shared NAT gateway (cheaper, not AZ-resilient) instead of one per AZ."
  type        = bool
  default     = false
}

variable "flow_log_retention_days" {
  description = "CloudWatch retention for VPC flow logs."
  type        = number
  default     = 90
}

variable "log_kms_key_arn" {
  description = "KMS key ARN used to encrypt the flow-log CloudWatch log group."
  type        = string
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
  default     = {}
}
