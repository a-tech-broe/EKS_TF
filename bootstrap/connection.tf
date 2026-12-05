# GitHub connection used by the in-VPC CodeBuild runner. It lives here, not with the runner,
# because authorizing it is a one-time manual step in the AWS console: keeping it outside the
# destroyable layers lets the pipeline rebuild everything without a human.
resource "aws_codeconnections_connection" "github" {
  name          = "${var.project}-${var.environment}-github"
  provider_type = "GitHub"
}
