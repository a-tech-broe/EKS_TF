#!/usr/bin/env bash
# Run before destroying the platform layer. Deletes every Ingress and LoadBalancer Service so the
# AWS Load Balancer Controller removes the ALBs/NLBs (and their security groups) it created.
# Load balancers left behind would block deleting the VPC.
# Env: CLUSTER_NAME, AWS_REGION. Needs kubectl with delete rights and elasticloadbalancing read access.
set -euo pipefail
: "${CLUSTER_NAME:?}" "${AWS_REGION:?}"

echo "Deleting Ingresses"
kubectl delete ingress --all --all-namespaces --wait=false || true

echo "Deleting LoadBalancer Services"
kubectl get svc --all-namespaces -o json \
  | jq -r '.items[] | select(.spec.type == "LoadBalancer") | "\(.metadata.namespace) \(.metadata.name)"' \
  | while read -r ns name; do
      kubectl -n "$ns" delete svc "$name" --wait=false
    done

count_lbs() {
  local total=0 n
  for key in "elbv2.k8s.aws/cluster" "kubernetes.io/cluster/${CLUSTER_NAME}"; do
    if [ "$key" = "elbv2.k8s.aws/cluster" ]; then
      n=$(aws resourcegroupstaggingapi get-resources --region "$AWS_REGION" \
        --resource-type-filters elasticloadbalancing:loadbalancer \
        --tag-filters "Key=${key},Values=${CLUSTER_NAME}" \
        --query 'length(ResourceTagMappingList)' --output text)
    else
      n=$(aws resourcegroupstaggingapi get-resources --region "$AWS_REGION" \
        --resource-type-filters elasticloadbalancing:loadbalancer \
        --tag-filters "Key=${key}" \
        --query 'length(ResourceTagMappingList)' --output text)
    fi
    total=$((total + n))
  done
  echo "$total"
}

echo "Waiting for Kubernetes-managed load balancers to be removed"
for _ in $(seq 1 60); do
  remaining=$(count_lbs)
  if [ "$remaining" -eq 0 ]; then
    echo "No Kubernetes-managed load balancers remain"
    exit 0
  fi
  echo "  ${remaining} remaining..."
  sleep 10
done

echo "::error::Load balancers still exist after 10 minutes; delete them manually before destroying the network layer"
exit 1
