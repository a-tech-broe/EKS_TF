# EKS_TF

Provision a production-grade EKS platform for application deployments on AWS with Terraform, deployed by a GitHub Actions pipeline with built-in security testing.

Built on the community [terraform-aws-modules](https://github.com/terraform-aws-modules) (`vpc`, `eks`, `eks-pod-identity`), wrapped in thin local modules so every environment shares the same opinions.

## Layout

```
bootstrap/                 Applied once by hand; never destroyed by the pipeline:
                           GitHub OIDC roles, GitHub connection for the CI runner, SSM settings
envs/dev/                  Four layers, each with its own state (eks/dev/<layer>.tfstate):
  network/                 VPC, CloudWatch Logs KMS key, CI runner security group
  cluster/                 EKS, managed node groups, AWS-managed add-ons, access entries
  runner/                  CodeBuild-hosted GitHub Actions runner inside the VPC
  platform/                AWS Load Balancer Controller, Cluster Autoscaler, gp3 StorageClass
modules/                   vpc, eks, platform-addons, kms-logs, github-runner
ci/scripts/                Smoke tests, security posture checks, teardown helpers, PR plan comment
.github/
  workflows/dev.yml        The pipeline
  workflows/main.yml       Required checks for pull requests into main
  workflows/static-checks.yml  Lint and security scans shared by both
  actions/terraform/       Plan -> Checkov plan scan -> apply/destroy for one layer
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

One workflow, [`.github/workflows/dev.yml`](.github/workflows/dev.yml), takes the environment from nothing to fully running, and back to nothing.

```
deploy   (push to dev, or Run workflow: deploy)
  validate + lint ─┐
  IaC/secret scan ─┴─> approve ─> network ─┬─> cluster ─┬─> platform ─> smoke + security tests
                     (dev-approval)        └─> runner  ─┘  (in-VPC runner)

destroy  (Run workflow: destroy, confirm "destroy-dev")
  approve ─> platform (removes K8s load balancers first) ─┬─> cluster ─┬─> network
                                                          └─> runner  ─┘

pull request -> dev
  validate + lint, IaC/secret scan, then a plan of every layer posted as PR comments

pull request -> main
  validate + lint, IaC/secret scan (required to merge; deploys nothing)
```

**Why one trigger can rebuild everything:** `network`, `cluster` and `runner` only call AWS APIs, so they run on GitHub-hosted runners. Only `platform` needs the Kubernetes API, and by the time it runs, the in-VPC runner it uses has already been created earlier in the same run. Everything a rebuild depends on lives in `bootstrap/` and is never destroyed: the OIDC roles, the one-time-authorized GitHub connection, and the SSM settings. It costs nothing to keep.

**Each layer runs:** `plan` → Checkov scan of the plan, which covers resources inside community modules too → `apply`, but only if the plan has changes. Re-running a deploy on a healthy environment changes nothing.

| Job | Runs on | AWS identity | Fails the run when |
|---|---|---|---|
| Format, validate, lint | GitHub-hosted | none | `fmt`, `validate`, `tflint` or `shellcheck` fails |
| IaC and secret scan | GitHub-hosted | none | Checkov or Trivy finds a HIGH/CRITICAL misconfiguration, or TruffleHog finds a secret. Findings also appear in the **Security** tab |
| Approve | GitHub-hosted | none | not approved. This is the single human gate (`dev-approval` environment) |
| Deploy / destroy layers | GitHub-hosted, or in-VPC for `platform` | `eks-tf-dev-github-deploy` | plan, plan scan or apply fails |
| Post-deploy tests | in-VPC CodeBuild runner | `eks-tf-dev-github-plan` (cluster view) | a smoke test or posture assertion fails. Trivy cluster and Prowler EKS scans are report-only |

**Post-deploy tests**

- [`ci/scripts/smoke-test.sh`](ci/scripts/smoke-test.sh): nodes Ready in both node groups, and CoreDNS, the LB controller, the autoscaler, EBS CSI, the VPC CNI and the Pod Identity agent rolled out. Also checks that the metrics API is available, gp3 is the default StorageClass, and no kube-system pods are failing.
- [`ci/scripts/posture-test.sh`](ci/scripts/posture-test.sh) checks the live cluster:
  - private endpoint on, and the public endpoint not open to `0.0.0.0/0`
  - secrets encrypted, all control-plane log types enabled, `API` auth mode, no access entry for the account root
  - on nodes: IMDSv2 required with hop limit 1, no public IPs, encrypted volumes
  - in Kubernetes: no `cluster-admin` binding for all users, no `system:anonymous` bindings

Full scanner reports go to `s3://skybroe-tfstate-694992586025/eks/reports/dev/<run>/`, and the logs show only counts. **Actions logs on a public repo are public.**

**Accepted findings** are listed, each with a reason, in [`.checkov.yaml`](.checkov.yaml), [`.trivyignore.yaml`](.trivyignore.yaml), and as `#checkov:skip` comments next to the code.

**Teardown safety.** The destroy path handles two problems that would otherwise break a later rebuild:
- It deletes Kubernetes-created load balancers before removing the controller. Left behind, they would block deleting the VPC.
- It removes the EKS log group that EKS sometimes recreates during cluster deletion. Deploys also adopt that log group if one is found, so a rebuild never fails on it.

### Security model

- No long-lived AWS keys. Jobs assume roles through GitHub OIDC; the trust policies allow only this repo:
  - the **plan** role can be assumed from pull requests and from runs on the `dev` branch
  - the **deploy** role can be assumed only from jobs in the `dev` GitHub environment, which is restricted to the `dev` branch and runs only after the `dev-approval` job is approved
- Both roles carry guardrails. They are denied access to S3 objects outside `eks/` in the state bucket, to DynamoDB tables other than the lock table, to SSM parameters outside `/eks-tf/*`, and to Secrets Manager values, and they cannot modify the pipeline's own IAM roles.
- `bootstrap/` is applied by hand, so the pipeline can't widen its own permissions.
- The CodeBuild runner's own role can only write logs and attach to the VPC.
- Fork PRs get no OIDC token and skip in-VPC jobs. Fork PR workflows need approval from a maintainer.
- Every third-party action is pinned to a commit SHA.

## One-time setup (already done for dev)

1. `bootstrap/`: run `terraform apply` with `api_allowed_cidrs` and `cluster_admin_arns` set in `bootstrap/terraform.tfvars` (git-ignored).
2. Authorize the GitHub connection. In the AWS console, open **Developer Tools → Settings → Connections**, select `eks-tf-dev-github`, click **Update pending connection**, and install the AWS Connector app on this repo.
3. In GitHub:
   - Create the `dev-approval` environment with required reviewers and deployment branch `dev`.
   - Create the `dev` environment with deployment branch `dev` and no reviewers.
   - Set fork PR workflows to require approval.
4. Push to `dev` (or **Actions → dev → Run workflow → deploy**) and approve.

## Day-to-day

- **Change infrastructure:** open a PR into `dev`, read the per-layer plan comments, merge, then approve.
- **Promote to `main`:** open a PR from `dev` into `main`. `main` is protected: changes go through a PR, *Static checks / Format, validate, lint* and *Static checks / IaC and secret scan* must pass, review threads must be resolved, and force pushes and deletion are blocked. This applies to admins too. Merge with a merge commit, not a squash, so `dev` stays an ancestor of `main`.
- **Tear down:** **Actions → dev → Run workflow → destroy**, type `destroy-dev`, approve.
- **Bring it all back:** **Actions → dev → Run workflow → deploy**, approve. It takes about 30–40 minutes.
- **Re-run the post-deploy tests:** **Run workflow → verify**. The environment must be deployed.
- **Change your IP / admins:** `aws ssm put-parameter --overwrite --name /eks-tf/dev/api-allowed-cidrs --type StringList --value "<cidr>,<cidr>"` (or `cluster-admin-arns`), then run deploy.
- **kubectl from your machine:** `aws eks update-kubeconfig --region us-east-1 --name eks-tf-dev`

## Adding an environment

Copy `envs/dev` to `envs/<env>`, change each layer's backend `key` and the `environment` default. Apply `bootstrap/` for the new environment, using its own state key and `-var environment=<env>`. Then copy the workflow, changing its names and its role and runner ARNs. For production:

- `single_nat_gateway = false` (one NAT gateway per AZ)
- `deletion_protection = true`
- `capacity_type = "ON_DEMAND"` for `general`, or add an on-demand group beside the Spot one
- Log retention of 365 days, and remove the `CKV_AWS_338` skip
- Consider `endpoint_public_access = false`, since CI already uses the private endpoint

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
