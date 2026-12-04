# AWS CodeBuild-hosted GitHub Actions runners inside the environment's VPC.
# Jobs whose runs-on label is "codebuild-<project name>-<run id>-<run attempt>" run here and reach
# the EKS API through its private endpoint, so the public endpoint stays restricted to your IPs.
#
# The runner's own IAM role can only write its logs and attach to the VPC. Jobs get AWS access
# by assuming the ci/iam roles through GitHub OIDC, which enforce branch/environment rules.

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

data "terraform_remote_state" "env" {
  backend = "s3"

  config = {
    bucket = var.state_bucket
    key    = "eks/${var.environment}/terraform.tfstate"
    region = var.region
  }
}

locals {
  name         = "${var.project}-${var.environment}-runner"
  account_id   = data.aws_caller_identity.current.account_id
  partition    = data.aws_partition.current.partition
  vpc_id       = data.terraform_remote_state.env.outputs.vpc_id
  subnet_ids   = data.terraform_remote_state.env.outputs.private_subnet_ids
  cluster_sg   = data.terraform_remote_state.env.outputs.cluster_security_group_id
  log_kms_key  = data.terraform_remote_state.env.outputs.log_kms_key_arn
  create_build = var.github_connection_authorized
}

################################################################################
# GitHub connection (complete the handshake once in the console)
################################################################################

resource "aws_codeconnections_connection" "github" {
  name          = "${var.project}-${var.environment}-github"
  provider_type = "GitHub"
}

################################################################################
# Networking
################################################################################

resource "aws_security_group" "runner" {
  name        = local.name
  description = "CodeBuild GitHub Actions runners for ${var.project}-${var.environment}"
  vpc_id      = local.vpc_id

  tags = { Name = local.name }
}

# HTTPS only: GitHub, Terraform/Helm registries, AWS APIs and the EKS endpoint.
# DNS goes to the VPC resolver, which security groups do not filter.
resource "aws_vpc_security_group_egress_rule" "runner_https" {
  security_group_id = aws_security_group.runner.id
  description       = "HTTPS egress"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_ingress_rule" "cluster_api_from_runner" {
  security_group_id            = local.cluster_sg
  description                  = "EKS private API endpoint from CI runners"
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  referenced_security_group_id = aws_security_group.runner.id
}

################################################################################
# Runner IAM role (logs + VPC attachment only)
################################################################################

data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["codebuild.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

resource "aws_iam_role" "runner" {
  name               = local.name
  assume_role_policy = data.aws_iam_policy_document.assume.json
}

data "aws_iam_policy_document" "runner" {
  #checkov:skip=CKV_AWS_111:CodeBuild VPC mode requires ec2 ENI actions on "*" (AWS docs); attachment is constrained to our subnets below
  #checkov:skip=CKV_AWS_356:CodeBuild VPC mode requires ec2 ENI actions on "*" (AWS docs); attachment is constrained to our subnets below
  statement {
    sid       = "Logs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.runner.arn}:*"]
  }

  statement {
    sid = "VpcNetworkInterfaces"
    actions = [
      "ec2:CreateNetworkInterface",
      "ec2:DescribeDhcpOptions",
      "ec2:DescribeNetworkInterfaces",
      "ec2:DeleteNetworkInterface",
      "ec2:DescribeSubnets",
      "ec2:DescribeSecurityGroups",
      "ec2:DescribeVpcs",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "VpcAttach"
    actions   = ["ec2:CreateNetworkInterfacePermission"]
    resources = ["arn:${local.partition}:ec2:${var.region}:${local.account_id}:network-interface/*"]

    condition {
      test     = "StringEquals"
      variable = "ec2:AuthorizedService"
      values   = ["codebuild.amazonaws.com"]
    }

    condition {
      test     = "ArnEquals"
      variable = "ec2:Subnet"
      values   = [for s in local.subnet_ids : "arn:${local.partition}:ec2:${var.region}:${local.account_id}:subnet/${s}"]
    }
  }

  statement {
    sid = "GitHubConnection"
    actions = [
      "codeconnections:GetConnection",
      "codeconnections:GetConnectionToken",
      "codeconnections:UseConnection",
      "codestar-connections:GetConnection",
      "codestar-connections:GetConnectionToken",
      "codestar-connections:UseConnection",
    ]
    resources = [
      aws_codeconnections_connection.github.arn,
      replace(aws_codeconnections_connection.github.arn, ":codeconnections:", ":codestar-connections:"),
    ]
  }
}

resource "aws_iam_role_policy" "runner" {
  name   = "runner"
  role   = aws_iam_role.runner.id
  policy = data.aws_iam_policy_document.runner.json
}

resource "aws_cloudwatch_log_group" "runner" {
  name              = "/aws/codebuild/${local.name}"
  retention_in_days = 30
  kms_key_id        = local.log_kms_key
}

################################################################################
# CodeBuild project + webhook (GitHub Actions runner mode)
################################################################################

resource "aws_codebuild_project" "runner" {
  count = local.create_build ? 1 : 0

  name                   = local.name
  description            = "GitHub Actions runner in the ${var.project}-${var.environment} VPC"
  service_role           = aws_iam_role.runner.arn
  build_timeout          = 120
  concurrent_build_limit = var.concurrent_build_limit

  artifacts {
    type = "NO_ARTIFACTS"
  }

  environment {
    type                        = "LINUX_CONTAINER"
    compute_type                = var.compute_type
    image                       = "aws/codebuild/amazonlinux-x86_64-standard:5.0"
    image_pull_credentials_type = "CODEBUILD"
    privileged_mode             = false
  }

  source {
    type     = "GITHUB"
    location = var.github_repository_url

    auth {
      type     = "CODECONNECTIONS"
      resource = aws_codeconnections_connection.github.arn
    }
  }

  vpc_config {
    vpc_id             = local.vpc_id
    subnets            = local.subnet_ids
    security_group_ids = [aws_security_group.runner.id]
  }

  logs_config {
    cloudwatch_logs {
      group_name = aws_cloudwatch_log_group.runner.name
    }
  }

  depends_on = [aws_iam_role_policy.runner]
}

resource "aws_codebuild_webhook" "runner" {
  count = local.create_build ? 1 : 0

  project_name = aws_codebuild_project.runner[0].name
  build_type   = "BUILD"

  filter_group {
    filter {
      type    = "EVENT"
      pattern = "WORKFLOW_JOB_QUEUED"
    }
  }
}
