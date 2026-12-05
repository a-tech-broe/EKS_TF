# Layer 2: EKS control plane, managed node groups, AWS-managed add-ons and access entries.
# AWS API only, so the pipeline applies it from a GitHub-hosted runner.

# Kept in SSM rather than git (the repo is public); created by bootstrap/.
data "aws_ssm_parameter" "api_allowed_cidrs" {
  name = "/${var.project}/${var.environment}/api-allowed-cidrs"
}

data "aws_ssm_parameter" "cluster_admin_arns" {
  name = "/${var.project}/${var.environment}/cluster-admin-arns"
}

locals {
  network   = data.terraform_remote_state.network.outputs
  bootstrap = data.terraform_remote_state.bootstrap.outputs

  # Marked sensitive so your IP is masked in plan output and public Actions logs.
  api_allowed_cidrs = sensitive([for c in split(",", data.aws_ssm_parameter.api_allowed_cidrs.value) : trimspace(c)])

  # IAM ARNs are used as map keys for access entries, which cannot be sensitive.
  human_admin_arns = [for a in split(",", nonsensitive(data.aws_ssm_parameter.cluster_admin_arns.value)) : trimspace(a)]
  cluster_admins   = concat(local.human_admin_arns, [local.bootstrap.deploy_role_arn])
}

module "eks" {
  source = "../../../modules/eks"

  cluster_name       = local.name
  kubernetes_version = var.kubernetes_version

  vpc_id                   = local.network.vpc_id
  node_subnet_ids          = local.network.private_subnet_ids
  control_plane_subnet_ids = local.network.intra_subnet_ids

  endpoint_public_access        = true
  endpoint_public_access_cidrs  = local.api_allowed_cidrs
  api_access_security_group_ids = { ci_runner = local.network.ci_runner_security_group_id }

  # Explicit lists: several identities (you, CI plan, CI deploy) run Terraform.
  cluster_admin_principal_arns  = local.cluster_admins
  cluster_viewer_principal_arns = [local.bootstrap.plan_role_arn]
  kms_key_administrators        = local.cluster_admins
  log_kms_key_arn               = local.network.log_kms_key_arn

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
