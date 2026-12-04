# Layer 4: in-cluster platform components (Helm releases, StorageClass) and their Pod Identity roles.
# Needs the Kubernetes API, so the pipeline applies it from the in-VPC CodeBuild runner.

module "platform_addons" {
  source = "../../../modules/platform-addons"

  cluster_name = local.cluster.cluster_name
  region       = var.region
  vpc_id       = data.terraform_remote_state.network.outputs.vpc_id
  tags         = local.tags
}
