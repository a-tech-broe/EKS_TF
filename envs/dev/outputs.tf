output "cluster_name" {
  description = "EKS cluster name."
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "Kubernetes API endpoint."
  value       = module.eks.cluster_endpoint
}

output "cluster_version" {
  description = "Kubernetes version."
  value       = module.eks.cluster_version
}

output "vpc_id" {
  description = "VPC ID."
  value       = module.vpc.vpc_id
}

output "private_subnet_ids" {
  description = "Private subnet IDs (used by ci/runner)."
  value       = module.vpc.private_subnet_ids
}

output "log_kms_key_arn" {
  description = "KMS key for CloudWatch log groups (also used by ci/runner)."
  value       = module.kms_logs.key_arn
}

output "cluster_security_group_id" {
  description = "Control-plane security group (used by ci/runner to reach the private API endpoint)."
  value       = module.eks.cluster_security_group_id
}

output "configure_kubectl" {
  description = "Run this to point kubectl at the cluster."
  value       = "aws eks update-kubeconfig --region ${var.region} --name ${module.eks.cluster_name}"
}
