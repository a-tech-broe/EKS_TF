# Layer 1: VPC, CloudWatch Logs KMS key, and the CI runner security group.
# AWS API only, so the pipeline applies it from a GitHub-hosted runner.

module "kms_logs" {
  source = "../../../modules/kms-logs"

  name = local.name
  tags = local.tags
}

module "vpc" {
  source = "../../../modules/vpc"

  name               = local.name
  cluster_name       = local.name
  cidr               = var.vpc_cidr
  availability_zones = ["us-east-1a", "us-east-1b", "us-east-1c"]

  # dev: one shared NAT gateway to save cost. Set false in prod for AZ resilience.
  single_nat_gateway = true

  flow_log_retention_days = 30
  log_kms_key_arn         = module.kms_logs.key_arn
  tags                    = local.tags
}

# Lives here (not in the runner layer) so the cluster layer can allow it on the API endpoint
# without depending on the runner layer; cluster and runner then apply in parallel.
resource "aws_security_group" "ci_runner" {
  name        = "${local.name}-ci-runner"
  description = "CodeBuild GitHub Actions runners for ${local.name}"
  vpc_id      = module.vpc.vpc_id

  tags = { Name = "${local.name}-ci-runner" }
}

# HTTPS only: GitHub, Terraform/Helm registries, AWS APIs and the EKS endpoint.
# DNS goes to the VPC resolver, which security groups do not filter.
resource "aws_vpc_security_group_egress_rule" "ci_runner_https" {
  security_group_id = aws_security_group.ci_runner.id
  description       = "HTTPS egress"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
