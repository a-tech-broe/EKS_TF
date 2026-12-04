# EKS_TF

Provision a production-grade EKS platform for application deployments on AWS with Terraform, deployed by a GitHub Actions pipeline with built-in security testing.

Built on the community [terraform-aws-modules](https://github.com/terraform-aws-modules) (`vpc`, `eks`, `eks-pod-identity`), wrapped in thin local modules so every environment shares the same opinions.

## Layout

```
modules/
  vpc/                     3-AZ VPC: public, private (nodes/pods) and intra (control plane) subnets,
                           NAT, KMS-encrypted flow logs, subnet tags for load balancer discovery
  eks/                     EKS cluster, managed node groups, AWS-managed add-ons, access entries
  platform-addons/         AWS Load Balancer Controller, Cluster Autoscaler, default gp3 StorageClass
  kms-logs/                Customer-managed KMS key for CloudWatch log groups
envs/
  dev/                     Root module for the dev environment (us-east-1)
ci/
  iam/                     GitHub OIDC roles for this repo: read-only "plan" and environment-gated "deploy"
  runner/                  AWS CodeBuild-hosted GitHub Actions runners inside the dev VPC
  scripts/                 Post-deploy smoke tests and security posture assertions
.github/workflows/
  terraform-dev.yml        The pipeline
```

## What you get

| Area | Setting |
|---|---|
| Network | /16 VPC across 3 AZs; nodes in private /20 subnets; control-plane ENIs in isolated intra subnets; VPC flow logs |
| API access | Private endpoint always on; public endpoint limited to the CIDRs in SSM (your IP); CI uses the private endpoint |
| Auth | EKS access entries (`API` mode, no `aws-auth` ConfigMap). Admins: the ARNs in SSM, plus the CI deploy role. The CI plan role gets read-only view |
| Pod IAM | EKS Pod Identity for every add-on (no node-role credentials shared with pods) |
| Encryption | Kubernetes secrets, CloudWatch logs and node volumes encrypted with KMS; encrypted default StorageClass |
| Nodes | AL2023 managed node groups: `system` (tainted `CriticalAddonsOnly`) and `general` (Spot in dev); IMDSv2 only, hop limit 1; SSM access instead of SSH; node auto-repair; rolling updates at 33% |
| Add-ons | vpc-cni (prefix delegation), CoreDNS (2 replicas + PDB), kube-proxy, pod-identity-agent, EBS CSI, metrics-server |
| Scaling | Cluster Autoscaler with auto-discovery of the managed node groups |
| Ingress | AWS Load Balancer Controller (ALB for Ingress, NLB for Services) |
| Logging | All control-plane log types to CloudWatch |
| State | Existing S3 bucket `skybroe-tfstate-694992586025` under `eks/`, DynamoDB lock table `skybroe-tf-locks` |

## Pipeline

```
PR -> dev            validate + tflint ─┐
                     IaC + secret scan ─┴─> plan + plan scan ─> plan posted as a PR comment

push to dev          validate + tflint ─┐
                     IaC + secret scan ─┴─> plan + plan scan ─> apply ─> smoke + security tests
                                                                (approval in
                                                                "dev" environment)
```

| Job | Runs on | AWS identity | Fails the build when |
|---|---|---|---|
| Format, validate, lint | GitHub-hosted | none | `terraform fmt`, `validate` (all stacks) or `tflint` fails |
| IaC and secret scan | GitHub-hosted | none | Checkov or Trivy finds a HIGH/CRITICAL misconfiguration, or TruffleHog finds a secret. Findings also appear in the repo's **Security** tab |
| Plan | CodeBuild runner in the VPC | `eks-tf-dev-github-plan` (read-only) | the plan errors, or Checkov flags the planned resources, including those inside community modules |
| Apply | CodeBuild runner in the VPC | `eks-tf-dev-github-deploy` | apply fails. Waits for a reviewer in the `dev` environment and applies exactly the saved plan (Terraform rejects it if state changed since) |
| Post-deploy tests | CodeBuild runner in the VPC | plan role (cluster view) | a smoke test or security posture assertion fails (see below). Trivy cluster and Prowler EKS scans are report-only |

**Post-deploy tests**

- [`ci/scripts/smoke-test.sh`](ci/scripts/smoke-test.sh): nodes Ready in both node groups, and CoreDNS, the LB controller, the autoscaler, EBS CSI, the VPC CNI and the Pod Identity agent rolled out. Also checks that the metrics API is available, gp3 is the default StorageClass, and no kube-system pods are failing.
- [`ci/scripts/posture-test.sh`](ci/scripts/posture-test.sh) checks the live cluster:
  - private endpoint on, and the public endpoint not open to `0.0.0.0/0`
  - secrets encrypted, all control-plane log types enabled, `API` auth mode, no access entry for the account root
  - on nodes: IMDSv2 required with hop limit 1, no public IPs, encrypted volumes
  - in Kubernetes: no `cluster-admin` binding for all users, no `system:anonymous` bindings

Full scanner reports are written to `s3://skybroe-tfstate-694992586025/eks/reports/dev/<run>/`, not to the Actions logs. **Actions logs and artifacts on a public repo are public**, so the logs show only counts. Saved plans live in the same bucket for the same reason.

**Accepted findings** are listed, each with a reason, in [`.checkov.yaml`](.checkov.yaml), [`.trivyignore.yaml`](.trivyignore.yaml), and as `#checkov:skip` comments next to the code.

### Security model

- No long-lived AWS keys. Jobs assume roles through GitHub OIDC; the trust policies allow only this repo:
  - the **plan** role can be assumed from pull requests and from pushes to `dev`
  - the **deploy** role can be assumed only from jobs in the `dev` GitHub environment, which needs a reviewer's approval
- Both roles carry guardrails. They are denied access to S3 objects outside `eks/` in the state bucket, to DynamoDB tables other than the lock table, to SSM parameters outside `/eks-tf/*`, and to Secrets Manager values, and they cannot modify the pipeline's own IAM roles. Other projects share this account, and the guardrails keep the pipeline out of their data.
- The CodeBuild runner's own role can only write logs and attach to the VPC; all AWS access comes from OIDC.
- Fork PRs get no OIDC token and skip the in-VPC jobs. **Turn on fork-PR approval** (step 6 below): on a public repo, a fork PR can otherwise edit the workflow to target the in-VPC runner.
- Every third-party action is pinned to a commit SHA.

## One-time setup

Run these steps in order, with AWS credentials allowed to create VPC, EKS, IAM and KMS resources. Steps 1–5 run from your machine; after that, the pipeline deploys.

**1. Store the API allowlist and cluster admins in SSM.** The repo is public, so these are kept out of git. Local runs and CI read the same values.

```sh
aws ssm put-parameter --region us-east-1 --type StringList \
  --name /eks-tf/dev/api-allowed-cidrs --value "$(curl -s https://checkip.amazonaws.com)/32"

# Comma-separated IAM ARNs that should be cluster admins (you, an SSO admin role, ...)
aws ssm put-parameter --region us-east-1 --type StringList \
  --name /eks-tf/dev/cluster-admin-arns --value "$(aws sts get-caller-identity --query Arn --output text)"
```

**2. Create the CI roles.** The cluster references these roles, so they must exist before it does.

```sh
cd ci/iam && terraform init && terraform apply
```

**3. Create the cluster** (about 15–20 minutes):

```sh
cd envs/dev && terraform init && terraform apply
$(terraform output -raw configure_kubectl) && kubectl get nodes
```

**4. Create the in-VPC runner.**

```sh
cd ci/runner && terraform init && terraform apply
```

Then authorize the connection that this creates. In the AWS console, open **Developer Tools → Settings → Connections**, select `eks-tf-dev-github`, click **Update pending connection**, and install the AWS Connector GitHub app on the `a-tech-broe/EKS_TF` repo. Then:

```sh
terraform apply -var github_connection_authorized=true   # creates the CodeBuild project + webhook
```

**5. Create the `dev` environment in GitHub.** Go to **Settings → Environments → New environment** and name it `dev`. Add yourself under **Required reviewers**. Under **Deployment branches**, choose **Selected branches** and add `dev`.

**6. Require approval for fork PR workflows.** Go to **Settings → Actions → General → Approval for running fork pull request workflows from contributors**, and choose **Require approval for all external contributors**.

**7. (Recommended) Protect the `dev` branch:** require pull requests, and require the `Format, validate, lint`, `IaC and secret scan` and `Plan (dev)` checks to pass.

After this, open PRs into `dev`; merging deploys after approval.

## Day-to-day

- **Change infrastructure:** open a PR into `dev`, review the plan comment, merge, then approve the deployment.
- **Re-run post-deploy tests:** go to **Actions → terraform-dev → Run workflow** on `dev`.
- **Change your IP / admins:** update the SSM parameter, then run the workflow (or apply locally).
- **`ci/iam` and `ci/runner`** are applied from your machine, not by the pipeline, so CI can't change its own permissions. PRs still validate and scan them.

## Adding an environment

Copy `envs/dev` to `envs/<env>`, change the backend `key`, create the `/eks-tf/<env>/*` SSM parameters, and apply `ci/iam` and `ci/runner` with `-var environment=<env>` (use separate state keys). Copy the workflow and change the names. For production:

- `single_nat_gateway = false` (one NAT gateway per AZ)
- `deletion_protection = true`
- `capacity_type = "ON_DEMAND"` for `general`, or add an on-demand group beside the Spot one
- Log retention of 365 days, and remove the `CKV_AWS_338` skip
- Consider `endpoint_public_access = false`, since CI already uses the private endpoint

## Tearing down dev

```sh
# Delete LoadBalancer Services and Ingresses first, so the controller removes the ALBs/NLBs it created.
cd ci/runner && terraform destroy
cd ../../envs/dev && terraform destroy
cd ../../ci/iam && terraform destroy
```

## Upgrading Kubernetes

1. Bump `kubernetes_version` by one minor version and apply. The control plane upgrades first, then node groups roll.
2. Set `cluster_autoscaler_chart_version` (in `modules/platform-addons`) to a chart whose app version matches the new minor version.
3. Managed add-ons follow `most_recent = true` and update on the next apply.

## Running the checks locally

```sh
terraform fmt -recursive
tflint --init && tflint --recursive --config "$PWD/.tflint.hcl"
checkov -d . --framework terraform --config-file .checkov.yaml
trivy config --severity HIGH,CRITICAL --ignorefile .trivyignore.yaml --skip-dirs '**/.terraform' .
```
