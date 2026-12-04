output "github_connection_arn" {
  description = "Finish the GitHub handshake for this connection in the AWS console, then set github_connection_authorized = true."
  value       = aws_codeconnections_connection.github.arn
}

output "github_connection_status" {
  description = "PENDING until the console handshake is done; must be AVAILABLE."
  value       = aws_codeconnections_connection.github.connection_status
}

output "codebuild_project_name" {
  description = "Workflows target this runner with runs-on: codebuild-<this name>-<run id>-<run attempt>."
  value       = local.name
}
