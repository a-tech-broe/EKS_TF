output "aws_load_balancer_controller_role_arn" {
  description = "IAM role used by the AWS Load Balancer Controller."
  value       = module.platform_addons.aws_load_balancer_controller_role_arn
}

output "cluster_autoscaler_role_arn" {
  description = "IAM role used by Cluster Autoscaler."
  value       = module.platform_addons.cluster_autoscaler_role_arn
}
