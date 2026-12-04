output "plan_role_arn" {
  description = "Role assumed by PR/plan and post-deploy security jobs."
  value       = aws_iam_role.plan.arn
}

output "deploy_role_arn" {
  description = "Role assumed by the environment-gated apply job."
  value       = aws_iam_role.deploy.arn
}
