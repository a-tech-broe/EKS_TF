output "aws_load_balancer_controller_role_arn" {
  description = "IAM role used by the AWS Load Balancer Controller."
  value       = module.aws_lb_controller_pod_identity.iam_role_arn
}

output "cluster_autoscaler_role_arn" {
  description = "IAM role used by Cluster Autoscaler."
  value       = module.cluster_autoscaler_pod_identity.iam_role_arn
}
