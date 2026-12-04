output "vpc_id" {
  description = "VPC ID."
  value       = module.vpc.vpc_id
}

output "private_subnet_ids" {
  description = "Private subnets (nodes, runner)."
  value       = module.vpc.private_subnet_ids
}

output "intra_subnet_ids" {
  description = "Intra subnets (EKS control-plane ENIs)."
  value       = module.vpc.intra_subnet_ids
}

output "log_kms_key_arn" {
  description = "KMS key for CloudWatch log groups."
  value       = module.kms_logs.key_arn
}

output "ci_runner_security_group_id" {
  description = "Security group for the CI runner."
  value       = aws_security_group.ci_runner.id
}
