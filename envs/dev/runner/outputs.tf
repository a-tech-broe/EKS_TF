output "project_name" {
  description = "CodeBuild project; workflows use runs-on: codebuild-<this>-<run id>-<run attempt>."
  value       = module.runner.project_name
}
