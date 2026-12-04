output "cluster_name" {
  description = "EKS cluster name."
  value       = module.eks.cluster_name
}

output "cluster_arn" {
  description = "EKS cluster ARN."
  value       = module.eks.cluster_arn
}

output "cluster_endpoint" {
  description = "Kubernetes API server endpoint."
  value       = module.eks.cluster_endpoint
}

output "cluster_certificate_authority_data" {
  description = "Base64-encoded cluster CA certificate."
  value       = module.eks.cluster_certificate_authority_data
}

output "cluster_version" {
  description = "Kubernetes version of the control plane."
  value       = module.eks.cluster_version
}

output "oidc_provider_arn" {
  description = "IAM OIDC provider ARN (for IRSA)."
  value       = module.eks.oidc_provider_arn
}

output "cluster_security_group_id" {
  description = "Security group on the control-plane ENIs; allow 443 from here to reach the private API endpoint."
  value       = module.eks.cluster_security_group_id
}

output "node_security_group_id" {
  description = "Security group shared by worker nodes."
  value       = module.eks.node_security_group_id
}

output "kms_key_arn" {
  description = "KMS key that encrypts Kubernetes secrets."
  value       = module.eks.kms_key_arn
}

output "eks_managed_node_groups" {
  description = "Managed node group attributes."
  value       = module.eks.eks_managed_node_groups
}
