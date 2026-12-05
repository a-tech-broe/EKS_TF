# GitHub Actions identities for this repository, via the account's existing GitHub OIDC provider.
#
#   plan role   - read-only. Assumable from pull requests and from pushes/dispatches on the deploy
#                 branch. Runs plans, plan scans and post-deploy security checks.
#   deploy role - admin. Assumable ONLY from jobs bound to the GitHub "<environment>" environment,
#                 which is restricted to the deploy branch. Those jobs run only after a job in the
#                 "<environment>-approval" environment has been approved by a reviewer.
#
# Fork pull requests never receive an OIDC token, so they cannot assume either role.

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

locals {
  name       = "${var.project}-${var.environment}"
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
  repo_sub   = var.github_oidc_subject_prefix

  state_bucket_arn = "arn:${local.partition}:s3:::${var.state_bucket}"
  lock_table_arn   = "arn:${local.partition}:dynamodb:${var.region}:${local.account_id}:table/${var.lock_table}"
  ssm_prefix_arn   = "arn:${local.partition}:ssm:${var.region}:${local.account_id}:parameter/${var.project}/*"
}

################################################################################
# Trust policies
################################################################################

data "aws_iam_policy_document" "plan_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "${local.repo_sub}:pull_request",
        "${local.repo_sub}:ref:refs/heads/${var.deploy_branch}",
      ]
    }
  }
}

data "aws_iam_policy_document" "deploy_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${local.repo_sub}:environment:${var.environment}"]
    }
  }
}

################################################################################
# Guardrails shared by both roles
# ReadOnlyAccess / AdministratorAccess would otherwise let this pipeline read other projects'
# state files, DynamoDB data and parameters in the same account.
################################################################################

data "aws_iam_policy_document" "guardrails" {
  statement {
    sid           = "DenyS3ObjectsOutsideProjectPrefix"
    effect        = "Deny"
    actions       = ["s3:GetObject*", "s3:PutObject*", "s3:DeleteObject*"]
    not_resources = ["${local.state_bucket_arn}/${var.state_key_prefix}*"]
  }

  statement {
    sid    = "DenyOtherDynamoDBData"
    effect = "Deny"
    actions = [
      "dynamodb:GetItem", "dynamodb:BatchGetItem", "dynamodb:Query", "dynamodb:Scan",
      "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:DeleteItem", "dynamodb:BatchWriteItem",
      "dynamodb:PartiQLSelect", "dynamodb:PartiQLInsert", "dynamodb:PartiQLUpdate", "dynamodb:PartiQLDelete",
    ]
    not_resources = [local.lock_table_arn]
  }

  # AWS-owned public parameters (/aws/service/..., e.g. the EKS-optimized AMI release) stay readable.
  statement {
    sid     = "DenyOtherParameters"
    effect  = "Deny"
    actions = ["ssm:GetParameter", "ssm:GetParameters", "ssm:GetParametersByPath", "ssm:GetParameterHistory"]
    not_resources = [
      local.ssm_prefix_arn,
      "arn:${local.partition}:ssm:${var.region}::parameter/aws/service/*",
    ]
  }

  statement {
    sid       = "DenySecretValues"
    effect    = "Deny"
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:BatchGetSecretValue"]
    resources = ["*"]
  }

  # The pipeline must not be able to widen its own access.
  statement {
    sid    = "DenyChangingPipelineIdentities"
    effect = "Deny"
    actions = [
      "iam:Create*", "iam:Update*", "iam:Put*", "iam:Delete*",
      "iam:Attach*", "iam:Detach*", "iam:Tag*", "iam:Untag*", "iam:Add*", "iam:Remove*",
    ]
    resources = [
      "arn:${local.partition}:iam::${local.account_id}:role/${local.name}-github-*",
      data.aws_iam_openid_connect_provider.github.arn,
    ]
  }
}

################################################################################
# Plan role (read-only)
################################################################################

resource "aws_iam_role" "plan" {
  name                 = "${local.name}-github-plan"
  description          = "GitHub Actions plan/scan role for ${var.github_repository} (${var.environment})"
  assume_role_policy   = data.aws_iam_policy_document.plan_trust.json
  max_session_duration = 3600
}

resource "aws_iam_role_policy_attachment" "plan_readonly" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/ReadOnlyAccess"
}

# Needed by Prowler's EKS checks in the post-deploy job.
resource "aws_iam_role_policy_attachment" "plan_security_audit" {
  role       = aws_iam_role.plan.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/SecurityAudit"
}

data "aws_iam_policy_document" "plan_extra" {
  statement {
    sid       = "StateLock"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:DeleteItem"]
    resources = [local.lock_table_arn]
  }

  # Security reports are saved here, not as Actions artifacts or logs, which anyone can read
  # on a public repo.
  statement {
    sid       = "SaveReports"
    actions   = ["s3:PutObject"]
    resources = ["${local.state_bucket_arn}/${var.state_key_prefix}reports/*"]
  }
}

resource "aws_iam_role_policy" "plan_extra" {
  name   = "terraform-plan"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.plan_extra.json
}

resource "aws_iam_role_policy" "plan_guardrails" {
  name   = "guardrails"
  role   = aws_iam_role.plan.id
  policy = data.aws_iam_policy_document.guardrails.json
}

################################################################################
# Deploy role (admin, environment-gated)
# Creating VPCs, EKS clusters, KMS keys and IAM roles for add-ons needs broad rights;
# the trust policy and the guardrails above are what limit it.
################################################################################

resource "aws_iam_role" "deploy" {
  name                 = "${local.name}-github-deploy"
  description          = "GitHub Actions deploy role for ${var.github_repository} (${var.environment}); environment-gated"
  assume_role_policy   = data.aws_iam_policy_document.deploy_trust.json
  max_session_duration = 7200 # EKS creation can take ~20 minutes; leave headroom.
}

resource "aws_iam_role_policy_attachment" "deploy_admin" {
  role       = aws_iam_role.deploy.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/AdministratorAccess"
}

resource "aws_iam_role_policy" "deploy_guardrails" {
  name   = "guardrails"
  role   = aws_iam_role.deploy.id
  policy = data.aws_iam_policy_document.guardrails.json
}
