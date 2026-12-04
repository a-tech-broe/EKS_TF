################################################################################
# IAM roles for AWS-managed add-ons (EKS Pod Identity)
################################################################################

module "vpc_cni_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name = "${var.cluster_name}-vpc-cni"

  attach_aws_vpc_cni_policy = true
  aws_vpc_cni_enable_ipv4   = true

  tags = var.tags
}

module "ebs_csi_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name = "${var.cluster_name}-ebs-csi"

  attach_aws_ebs_csi_policy = true

  tags = var.tags
}

################################################################################
# EKS cluster
################################################################################

locals {
  # Keys must be known at plan time, so they are derived from the ARN strings.
  admin_access_entries = {
    for arn in var.cluster_admin_principal_arns : "admin-${replace(arn, "/[^a-zA-Z0-9-]/", "-")}" => {
      principal_arn = arn
      policy_associations = {
        admin = {
          policy_arn   = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
          access_scope = { type = "cluster" }
        }
      }
    }
  }

  viewer_access_entries = {
    for arn in var.cluster_viewer_principal_arns : "viewer-${replace(arn, "/[^a-zA-Z0-9-]/", "-")}" => {
      principal_arn = arn
      policy_associations = {
        view = {
          policy_arn   = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminViewPolicy"
          access_scope = { type = "cluster" }
        }
      }
    }
  }
}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.30"

  name               = var.cluster_name
  kubernetes_version = var.kubernetes_version

  vpc_id                   = var.vpc_id
  subnet_ids               = var.node_subnet_ids
  control_plane_subnet_ids = var.control_plane_subnet_ids

  endpoint_private_access      = true
  endpoint_public_access       = var.endpoint_public_access
  endpoint_public_access_cidrs = var.endpoint_public_access_cidrs

  security_group_additional_rules = {
    for name, sg in var.api_access_security_group_ids : "ingress_api_from_${name}" => {
      description              = "Kubernetes API from ${name}"
      protocol                 = "tcp"
      from_port                = 443
      to_port                  = 443
      type                     = "ingress"
      source_security_group_id = sg
    }
  }

  deletion_protection = var.deletion_protection

  # Access entries only; the aws-auth ConfigMap is not used.
  authentication_mode                      = "API"
  enable_cluster_creator_admin_permissions = var.enable_cluster_creator_admin_permissions
  access_entries                           = merge(local.admin_access_entries, local.viewer_access_entries)

  # Envelope-encrypt Kubernetes secrets with a module-managed KMS key.
  encryption_config = {
    resources = ["secrets"]
  }
  kms_key_administrators = var.kms_key_administrators

  enabled_log_types                      = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
  cloudwatch_log_group_retention_in_days = var.log_retention_days
  cloudwatch_log_group_kms_key_id        = var.log_kms_key_arn

  # Kept for compatibility with tools that still use IRSA; this stack uses Pod Identity.
  enable_irsa = true

  addons = {
    # Must exist before nodes join so pods get IPs and credentials immediately.
    vpc-cni = {
      before_compute = true
      pod_identity_association = [{
        role_arn        = module.vpc_cni_pod_identity.iam_role_arn
        service_account = "aws-node"
      }]
      configuration_values = jsonencode({
        env = {
          # More pods per node on Nitro instances.
          ENABLE_PREFIX_DELEGATION = "true"
          WARM_PREFIX_TARGET       = "1"
        }
      })
    }
    eks-pod-identity-agent = {
      before_compute = true
    }
    kube-proxy = {}
    coredns = {
      configuration_values = jsonencode({
        replicaCount = 2
        podDisruptionBudget = {
          enabled        = true
          maxUnavailable = 1
        }
      })
    }
    aws-ebs-csi-driver = {
      pod_identity_association = [{
        role_arn        = module.ebs_csi_pod_identity.iam_role_arn
        service_account = "ebs-csi-controller-sa"
      }]
    }
    metrics-server = {}
  }

  eks_managed_node_groups = {
    for name, ng in var.node_groups : name => {
      instance_types = ng.instance_types
      capacity_type  = ng.capacity_type
      ami_type       = ng.ami_type

      min_size     = ng.min_size
      max_size     = ng.max_size
      desired_size = ng.desired_size

      labels = merge({ "node-group" = name }, ng.labels)
      taints = ng.taints

      # Encrypted gp3 root volume.
      block_device_mappings = {
        xvda = {
          device_name = "/dev/xvda"
          ebs = {
            volume_size           = ng.disk_size_gb
            volume_type           = "gp3"
            encrypted             = true
            delete_on_termination = true
          }
        }
      }

      # IMDSv2 only, hop limit 1: pods cannot read node credentials.
      metadata_options = {
        http_endpoint               = "enabled"
        http_tokens                 = "required"
        http_put_response_hop_limit = 1
      }

      # SSM Session Manager instead of SSH.
      iam_role_additional_policies = {
        ssm = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
      }

      # Replace at most a third of the group at a time during upgrades.
      update_config = {
        max_unavailable_percentage = 33
      }

      node_repair_config = {
        enabled = true
      }
    }
  }

  tags = var.tags
}
