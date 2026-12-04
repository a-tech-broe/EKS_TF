locals {
  name = "${var.project}-${var.environment}"

  tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
  }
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
  endpoint_public_access_cidrs = var.endpoint_public_access_cidrs
  cluster_admin_principal_arns = var.cluster_admin_principal_arns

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
