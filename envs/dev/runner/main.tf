# Layer 3: CodeBuild-hosted GitHub Actions runner inside the VPC. Jobs that need the
# Kubernetes API (platform apply, post-deploy tests) run on it and use the private endpoint.
# AWS API only, so the pipeline applies it from a GitHub-hosted runner, in parallel with cluster.

module "runner" {
  source = "../../../modules/github-runner"

  name                  = "${local.name}-runner"
  github_repository_url = var.github_repository_url
  github_connection_arn = data.terraform_remote_state.bootstrap.outputs.github_connection_arn

  vpc_id            = data.terraform_remote_state.network.outputs.vpc_id
  subnet_ids        = data.terraform_remote_state.network.outputs.private_subnet_ids
  security_group_id = data.terraform_remote_state.network.outputs.ci_runner_security_group_id
  log_kms_key_arn   = data.terraform_remote_state.network.outputs.log_kms_key_arn
}
