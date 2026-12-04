data "aws_caller_identity" "current" {}

# Kept in SSM rather than git (the repo is public) so local runs and CI read identical values.
# See README > "One-time setup" for how to create them.
data "aws_ssm_parameter" "api_allowed_cidrs" {
  name = "/${var.project}/${var.environment}/api-allowed-cidrs"
}

data "aws_ssm_parameter" "cluster_admin_arns" {
  name = "/${var.project}/${var.environment}/cluster-admin-arns"
}

locals {
  name = "${var.project}-${var.environment}"

  tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
  }

  # Roles created by ci/iam. Names are fixed, so ARNs are known without a remote-state lookup.
  github_deploy_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${local.name}-github-deploy"
  github_plan_role_arn   = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${local.name}-github-plan"

  # Marked sensitive so your IP is masked in plan output and public Actions logs.
  api_allowed_cidrs = sensitive([for c in split(",", data.aws_ssm_parameter.api_allowed_cidrs.value) : trimspace(c)])

  # IAM ARNs are used as map keys for access entries, which cannot be sensitive.
  human_admin_arns = [for a in split(",", nonsensitive(data.aws_ssm_parameter.cluster_admin_arns.value)) : trimspace(a)]
  cluster_admins   = concat(local.human_admin_arns, [local.github_deploy_role_arn])
}

module "kms_logs" {
  source = "../../modules/kms-logs"

  name = local.name
  tags = local.tags
}

module "vpc" {
  source = "../../modules/vpc"

  name         = local.name
  cluster_name = local.name
  cidr         = var.vpc_cidr
  az_count     = 3

  # dev: one shared NAT gateway to save cost. Set false in prod for AZ resilience.
  single_nat_gateway = true

  flow_log_retention_days = 30
  log_kms_key_arn         = module.kms_logs.key_arn
  tags                    = local.tags
}

module "eks" {
  source = "../../modules/eks"

  cluster_name       = local.name
  kubernetes_version = var.kubernetes_version

  vpc_id                   = module.vpc.vpc_id
  node_subnet_ids          = module.vpc.private_subnet_ids
  control_plane_subnet_ids = module.vpc.intra_subnet_ids

  endpoint_public_access       = true
  endpoint_public_access_cidrs = local.api_allowed_cidrs

  # Explicit lists: several identities (you, CI plan, CI deploy) run this stack.
  cluster_admin_principal_arns  = local.cluster_admins
  cluster_viewer_principal_arns = [local.github_plan_role_arn]
  kms_key_administrators        = local.cluster_admins
  log_kms_key_arn               = module.kms_logs.key_arn

  # dev can be torn down freely. Set true in prod.
  deletion_protection = false
  log_retention_days  = 30

  node_groups = {
    # Dedicated to cluster-critical add-ons (CoreDNS, LB controller, autoscaler).
    system = {
      instance_types = ["m7i.large"]
      min_size       = 2
      max_size       = 3
      desired_size   = 2
      labels         = { workload = "system" }
      taints = {
        critical = {
          key    = "CriticalAddonsOnly"
          value  = "true"
          effect = "NO_SCHEDULE"
        }
      }
    }

    # Application workloads. Spot with several similar types for dev; use ON_DEMAND in prod.
    general = {
      instance_types = ["m7i.large", "m6i.large", "m5.large", "m7a.large"]
      capacity_type  = "SPOT"
      min_size       = 2
      max_size       = 6
      desired_size   = 2
      labels         = { workload = "general" }
    }
  }

  tags = local.tags
}

module "platform_addons" {
  source = "../../modules/platform-addons"

  cluster_name = module.eks.cluster_name
  region       = var.region
  vpc_id       = module.vpc.vpc_id
  tags         = local.tags

  # Controllers need running nodes and the CNI before they can schedule.
  depends_on = [module.eks]
}
