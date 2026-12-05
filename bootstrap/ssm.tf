# Environment settings read by envs/<env>/cluster. Kept in SSM rather than git (the repo is
# public) so local runs and CI see the same values. Terraform sets the initial values only;
# change them afterwards with `aws ssm put-parameter --overwrite`.

resource "aws_ssm_parameter" "api_allowed_cidrs" {
  #checkov:skip=CKV2_AWS_34:Not secret (CIDRs / IAM ARNs); StringList cannot be SecureString
  name        = "/${var.project}/${var.environment}/api-allowed-cidrs"
  description = "CIDRs allowed to reach the public EKS API endpoint"
  type        = "StringList"
  value       = join(",", var.api_allowed_cidrs)

  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_ssm_parameter" "cluster_admin_arns" {
  #checkov:skip=CKV2_AWS_34:Not secret (CIDRs / IAM ARNs); StringList cannot be SecureString
  name        = "/${var.project}/${var.environment}/cluster-admin-arns"
  description = "IAM ARNs granted cluster-admin through EKS access entries"
  type        = "StringList"
  value       = join(",", var.cluster_admin_arns)

  lifecycle {
    ignore_changes = [value]
  }
}
