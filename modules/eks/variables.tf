variable "cluster_name" {
  description = "EKS cluster name."
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes minor version for the control plane and node groups."
  type        = string
}

variable "vpc_id" {
  description = "VPC the cluster runs in."
  type        = string
}

variable "node_subnet_ids" {
  description = "Private subnets for worker nodes."
  type        = list(string)
}

variable "control_plane_subnet_ids" {
  description = "Subnets for the EKS control-plane ENIs (intra subnets)."
  type        = list(string)
}

variable "endpoint_public_access" {
  description = "Expose the Kubernetes API endpoint publicly (restricted by endpoint_public_access_cidrs). Private access is always on."
  type        = bool
  default     = true
}

variable "endpoint_public_access_cidrs" {
  description = "CIDRs allowed to reach the public API endpoint. Lock this to your office/VPN/CI egress IPs."
  type        = list(string)

  validation {
    condition     = alltrue([for c in var.endpoint_public_access_cidrs : can(cidrnetmask(c))])
    error_message = "Every entry must be a valid IPv4 CIDR."
  }
}

variable "api_access_security_group_ids" {
  description = "Security groups allowed to reach the private API endpoint on 443, keyed by a static name (e.g. { ci_runner = sg-... })."
  type        = map(string)
  default     = {}
}

variable "cluster_admin_principal_arns" {
  description = "IAM role/user ARNs granted cluster-admin through EKS access entries."
  type        = list(string)
  default     = []
}

variable "cluster_viewer_principal_arns" {
  description = "IAM role/user ARNs granted cluster-wide read access (AmazonEKSAdminViewPolicy) through EKS access entries."
  type        = list(string)
  default     = []
}

variable "enable_cluster_creator_admin_permissions" {
  description = <<-EOT
    Give the identity running Terraform cluster-admin. Leave false when more than one identity
    runs Terraform (for example you locally and CI): the entry would follow whoever ran last.
    List every admin in cluster_admin_principal_arns instead.
  EOT
  type        = bool
  default     = false
}

variable "kms_key_administrators" {
  description = "IAM ARNs that administer the secrets-encryption KMS key. Set explicitly; the module default is whoever runs Terraform, which flips between identities."
  type        = list(string)

  validation {
    condition     = length(var.kms_key_administrators) > 0
    error_message = "Provide at least one KMS key administrator."
  }
}

variable "log_kms_key_arn" {
  description = "KMS key ARN used to encrypt the control-plane CloudWatch log group."
  type        = string
}

variable "deletion_protection" {
  description = "Prevent the cluster from being deleted until this is turned off."
  type        = bool
  default     = true
}

variable "log_retention_days" {
  description = "CloudWatch retention for control-plane logs."
  type        = number
  default     = 90
}

variable "node_groups" {
  description = "EKS managed node groups, keyed by name."
  type = map(object({
    instance_types = list(string)
    capacity_type  = optional(string, "ON_DEMAND")
    ami_type       = optional(string, "AL2023_x86_64_STANDARD")
    min_size       = number
    max_size       = number
    desired_size   = number
    disk_size_gb   = optional(number, 50)
    labels         = optional(map(string), {})
    taints = optional(map(object({
      key    = string
      value  = optional(string)
      effect = string
    })), {})
  }))

  validation {
    condition     = alltrue([for ng in values(var.node_groups) : contains(["ON_DEMAND", "SPOT"], ng.capacity_type)])
    error_message = "capacity_type must be ON_DEMAND or SPOT."
  }

  validation {
    condition     = alltrue([for ng in values(var.node_groups) : ng.min_size <= ng.desired_size && ng.desired_size <= ng.max_size])
    error_message = "Each node group needs min_size <= desired_size <= max_size."
  }
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
  default     = {}
}
