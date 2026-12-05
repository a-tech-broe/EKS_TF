output "project_name" {
  description = "CodeBuild project name. Workflows use runs-on: codebuild-<this>-<run id>-<run attempt>."
  value       = aws_codebuild_project.runner.name
}

output "role_arn" {
  description = "IAM role of the runner (logs and VPC attachment only)."
  value       = aws_iam_role.runner.arn
}
