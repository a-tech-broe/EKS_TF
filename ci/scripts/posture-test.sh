#!/usr/bin/env bash
# SC2015: "cond && pass || bad" is safe because pass() only echoes and cannot fail.
# SC2016: backticks below are JMESPath literals, not shell.
# shellcheck disable=SC2015,SC2016
# Post-deploy security posture assertions. Each check fails the pipeline if the live cluster has
# drifted from the security settings this repository is meant to enforce.
# Needs: AWS read access (ReadOnlyAccess), jq, kubectl with read access. Env: CLUSTER_NAME, AWS_REGION.
set -euo pipefail

: "${CLUSTER_NAME:?}" "${AWS_REGION:?}"

fail=0
pass() { echo "PASS  $*"; }
bad()  { echo "FAIL  $*"; fail=1; }

cluster=$(aws eks describe-cluster --name "$CLUSTER_NAME" --region "$AWS_REGION" --query cluster --output json)
q() { jq -r "$1" <<<"$cluster"; }

echo "== Control plane"
[ "$(q '.resourcesVpcConfig.endpointPrivateAccess')" = "true" ] && pass "private API endpoint enabled" || bad "private API endpoint disabled"

if [ "$(q '.resourcesVpcConfig.endpointPublicAccess')" = "true" ]; then
  if q '.resourcesVpcConfig.publicAccessCidrs[]' | grep -qx '0.0.0.0/0'; then
    bad "public API endpoint is open to 0.0.0.0/0"
  else
    pass "public API endpoint restricted to $(q '.resourcesVpcConfig.publicAccessCidrs | length') CIDR(s)"
  fi
else
  pass "public API endpoint disabled"
fi

if q '.encryptionConfig[]?.resources[]?' | grep -qx secrets; then pass "secrets envelope-encrypted with KMS"; else bad "secrets encryption not enabled"; fi

missing_logs=$(jq -r '
  ["api","audit","authenticator","controllerManager","scheduler"] - [.logging.clusterLogging[] | select(.enabled) | .types[]] | join(",")' <<<"$cluster")
[ -z "$missing_logs" ] && pass "all control-plane log types enabled" || bad "control-plane logs disabled: $missing_logs"

[ "$(q '.accessConfig.authenticationMode')" = "API" ] && pass "authentication mode is API (access entries only)" || bad "authentication mode is $(q '.accessConfig.authenticationMode'), expected API"

if aws eks list-access-entries --cluster-name "$CLUSTER_NAME" --region "$AWS_REGION" --query 'accessEntries' --output text | tr '\t' '\n' | grep -q ':root$'; then
  bad "account root has a cluster access entry"
else
  pass "no access entry for the account root"
fi

echo "== Log encryption"
for lg in "/aws/eks/${CLUSTER_NAME}/cluster" "/aws/codebuild/${CLUSTER_NAME}-runner" $(aws logs describe-log-groups --region "$AWS_REGION" \
    --log-group-name-prefix /aws/vpc-flow-log/ --query 'logGroups[].logGroupName' --output text); do
  key=$(aws logs describe-log-groups --region "$AWS_REGION" --log-group-name-prefix "$lg" \
    --query "logGroups[?logGroupName=='${lg}'].kmsKeyId | [0]" --output text)
  if [ -n "$key" ] && [ "$key" != "None" ]; then pass "log group ${lg} encrypted with KMS"; else bad "log group ${lg} not KMS-encrypted (or missing)"; fi
done

echo "== Worker nodes"
instances=$(aws ec2 describe-instances --region "$AWS_REGION" \
  --filters "Name=tag:eks:cluster-name,Values=${CLUSTER_NAME}" "Name=instance-state-name,Values=running" \
  --query 'Reservations[].Instances[].{id:InstanceId,tokens:MetadataOptions.HttpTokens,hops:MetadataOptions.HttpPutResponseHopLimit,public:PublicIpAddress}' \
  --output json)
count=$(jq length <<<"$instances")
if [ "$count" -eq 0 ]; then
  bad "no running worker instances found"
else
  imdsv1=$(jq -r '[.[] | select(.tokens != "required") | .id] | join(",")' <<<"$instances")
  [ -z "$imdsv1" ] && pass "IMDSv2 required on all $count instance(s)" || bad "IMDSv1 allowed on: $imdsv1"

  hops=$(jq -r '[.[] | select(.hops > 1) | .id] | join(",")' <<<"$instances")
  [ -z "$hops" ] && pass "IMDS hop limit 1 (pods cannot reach node credentials)" || bad "IMDS hop limit > 1 on: $hops"

  public=$(jq -r '[.[] | select(.public != null) | .id] | join(",")' <<<"$instances")
  [ -z "$public" ] && pass "no worker node has a public IP" || bad "worker nodes with public IPs: $public"

  volumes=$(aws ec2 describe-volumes --region "$AWS_REGION" \
    --filters "Name=attachment.instance-id,Values=$(jq -r '[.[].id] | join(",")' <<<"$instances")" \
    --query 'Volumes[?Encrypted==`false`].VolumeId' --output text)
  [ -z "$volumes" ] && pass "all node volumes encrypted" || bad "unencrypted node volumes: $volumes"
fi

echo "== Kubernetes"
privileged_bindings=$(kubectl get clusterrolebindings -o json | jq -r '
  .items[] | select(.roleRef.name == "cluster-admin")
  | select(any(.subjects[]?; .kind == "Group" and (.name == "system:unauthenticated" or .name == "system:authenticated")))
  | .metadata.name')
[ -z "$privileged_bindings" ] && pass "cluster-admin not bound to all authenticated/unauthenticated users" || bad "cluster-admin bound broadly: $privileged_bindings"

anon=$(kubectl get clusterrolebindings,rolebindings -A -o json | jq -r '
  .items[] | select(any(.subjects[]?; .name == "system:anonymous")) | "\(.kind)/\(.metadata.name)"')
[ -z "$anon" ] && pass "no bindings for system:anonymous" || bad "bindings for system:anonymous: $anon"

echo
if [ "$fail" -ne 0 ]; then echo "Security posture checks FAILED"; exit 1; fi
echo "Security posture checks passed"
