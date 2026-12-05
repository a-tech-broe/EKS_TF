#!/usr/bin/env bash
# EKS can recreate its control-plane log group while a cluster is being deleted. That orphaned
# group would make the next rebuild fail with ResourceAlreadyExistsException.
#
#   eks-log-group.sh adopt   - before applying the cluster layer: import an orphaned group into state
#   eks-log-group.sh delete  - after destroying the cluster layer: delete a group EKS recreated
#
# Env: CLUSTER_NAME, AWS_REGION. "adopt" runs in the cluster layer directory after terraform init.
set -euo pipefail
: "${CLUSTER_NAME:?}" "${AWS_REGION:?}"

log_group="/aws/eks/${CLUSTER_NAME}/cluster"
address='module.eks.module.eks.aws_cloudwatch_log_group.this[0]'

exists=$(aws logs describe-log-groups --region "$AWS_REGION" --log-group-name-prefix "$log_group" \
  --query "length(logGroups[?logGroupName=='${log_group}'])" --output text)

case "${1:-}" in
  adopt)
    # Capture first: piping into grep -q under pipefail fails on a match (SIGPIPE to terraform).
    managed=$(terraform state list 2>/dev/null || true)
    if [ "$exists" -eq 1 ] && ! grep -qxF "$address" <<<"$managed"; then
      echo "Adopting orphaned log group ${log_group}"
      terraform import -lock-timeout=10m "$address" "$log_group"
    else
      echo "Nothing to adopt"
    fi
    ;;
  delete)
    if [ "$exists" -eq 1 ]; then
      echo "Deleting log group ${log_group} recreated by EKS during cluster deletion"
      aws logs delete-log-group --region "$AWS_REGION" --log-group-name "$log_group"
    else
      echo "No orphaned log group"
    fi
    ;;
  *)
    echo "usage: $0 adopt|delete" >&2
    exit 2
    ;;
esac
