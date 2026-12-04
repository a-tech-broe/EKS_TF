# EKS_TF

Provision a production-grade EKS platform for application deployments on AWS with Terraform.

Built on the community [terraform-aws-modules](https://github.com/terraform-aws-modules) (`vpc`, `eks`, `eks-pod-identity`), wrapped in thin local modules so every environment shares the same opinions.

## Layout

```
modules/
  vpc/                     3-AZ VPC: public, private (nodes/pods) and intra (control plane) subnets,
                           NAT, flow logs, subnet tags for load balancer discovery
  eks/                     EKS cluster, managed node groups, AWS-managed add-ons
  platform-addons/         AWS Load Balancer Controller, Cluster Autoscaler, default gp3 StorageClass
envs/
  dev/                     Root module for the dev environment (us-east-1)
```

## What you get

| Area | Setting |
|---|---|
| Network | /16 VPC across 3 AZs; nodes in private /20 subnets; control-plane ENIs in isolated intra subnets; VPC flow logs |
| API access | Private endpoint always on; public endpoint limited to `endpoint_public_access_cidrs` |
| Auth | EKS access entries (`API` mode, no `aws-auth` ConfigMap); admins set through `cluster_admin_principal_arns` |
| Pod IAM | EKS Pod Identity for every add-on (no node-role credentials shared with pods) |
| Encryption | Kubernetes secrets encrypted with a KMS key; encrypted gp3 node volumes; encrypted default StorageClass |
| Nodes | AL2023 managed node groups: `system` (tainted `CriticalAddonsOnly`) and `general` (Spot in dev); IMDSv2 only, hop limit 1; SSM access instead of SSH; node auto-repair; rolling updates at 33% |
| Add-ons | vpc-cni (prefix delegation), CoreDNS (2 replicas + PDB), kube-proxy, pod-identity-agent, EBS CSI, metrics-server |
| Scaling | Cluster Autoscaler with auto-discovery of the managed node groups |
| Ingress | AWS Load Balancer Controller (ALB for Ingress, NLB for Services) |
| Logging | All control-plane log types to CloudWatch |
| State | Existing S3 bucket `skybroe-tfstate-694992586025` (key `eks/<env>/terraform.tfstate`), DynamoDB lock table `skybroe-tf-locks` |

## Prerequisites

- Terraform >= 1.10, AWS CLI v2, kubectl
- AWS credentials allowed to create VPC, EKS, IAM and KMS resources, and to read/write the state bucket and lock table

## Usage

### Deploy dev

```sh
cd envs/dev
cp terraform.tfvars.example terraform.tfvars   # set your IP in endpoint_public_access_cidrs
terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

Expect about 15–20 minutes. Then:

```sh
$(terraform output -raw configure_kubectl)
kubectl get nodes
```

### Adding an environment

Copy `envs/dev` to `envs/<env>`, change the backend `key`, and adjust `main.tf`. For production:

- `single_nat_gateway = false` (one NAT gateway per AZ)
- `deletion_protection = true`
- `capacity_type = "ON_DEMAND"` for `general`, or add an on-demand group beside the Spot one
- Longer log retention (90+ days)
- Consider `endpoint_public_access = false` and reaching the API over VPN or Direct Connect

### Tearing down dev

```sh
# Delete LoadBalancer Services and Ingresses first, so the controller removes the ALBs/NLBs it created.
cd envs/dev && terraform destroy
```

## Upgrading Kubernetes

1. Bump `kubernetes_version` by one minor version and apply. The control plane upgrades first, then node groups roll.
2. Set `cluster_autoscaler_chart_version` (in `modules/platform-addons`) to a chart whose app version matches the new minor version.
3. Managed add-ons follow `most_recent = true` and update on the next apply.

## Linting

```sh
terraform fmt -recursive
tflint --init && tflint --recursive --config "$PWD/.tflint.hcl"
```
