variable "cluster_name" {
  description = "EKS cluster name."
  type        = string
}

variable "region" {
  description = "AWS region of the cluster."
  type        = string
}

variable "vpc_id" {
  description = "VPC the cluster runs in (for the AWS Load Balancer Controller)."
  type        = string
}

variable "aws_load_balancer_controller_chart_version" {
  description = "Helm chart version of aws-load-balancer-controller."
  type        = string
  default     = "3.7.1"
}

variable "cluster_autoscaler_chart_version" {
  description = "Helm chart version of cluster-autoscaler. Its app version should match the cluster's Kubernetes minor version."
  type        = string
  default     = "9.61.0"
}

variable "tags" {
  description = "Tags applied to AWS resources."
  type        = map(string)
  default     = {}
}
