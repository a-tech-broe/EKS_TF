output "plan_role_arn" {
  description = "Role assumed by plan and post-deploy test jobs."
  value       = aws_iam_role.plan.arn
}

output "deploy_role_arn" {
  description = "Role assumed by apply/destroy jobs in the GitHub environment."
  value       = aws_iam_role.deploy.arn
}

output "github_connection_arn" {
  description = "CodeConnections connection used by the CodeBuild runner."
  value       = aws_codeconnections_connection.github.arn
}

output "github_connection_status" {
  description = "Must be AVAILABLE before the pipeline can create the runner. Authorize it once in the AWS console."
  value       = aws_codeconnections_connection.github.connection_status
}

output "api_allowed_cidrs_parameter" {
  description = "SSM parameter holding the API allowlist."
  value       = aws_ssm_parameter.api_allowed_cidrs.name
}

output "cluster_admin_arns_parameter" {
  description = "SSM parameter holding the cluster admin ARNs."
  value       = aws_ssm_parameter.cluster_admin_arns.name
}
