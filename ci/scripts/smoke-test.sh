#!/usr/bin/env bash
# Post-deploy smoke tests: is the cluster up, and are the platform components healthy?
# Needs kubectl pointed at the cluster with read access (AmazonEKSAdminViewPolicy is enough).
set -euo pipefail

fail=0
pass() { echo "PASS  $*"; }
bad()  { echo "FAIL  $*"; fail=1; }

echo "== Nodes"
if kubectl wait --for=condition=Ready nodes --all --timeout=5m >/dev/null; then
  pass "all nodes Ready ($(kubectl get nodes --no-headers | wc -l | tr -d ' ') nodes)"
else
  bad "not every node is Ready"
  kubectl get nodes -o wide || true
fi

for group in system general; do
  count=$(kubectl get nodes -l "node-group=${group}" --no-headers 2>/dev/null | wc -l | tr -d ' ')
  if [ "$count" -ge 1 ]; then pass "node group '${group}' has ${count} node(s)"; else bad "node group '${group}' has no nodes"; fi
done

echo "== kube-system workloads"
check_rollout() { # <description> <kubectl rollout args...>
  local desc=$1; shift
  if kubectl -n kube-system rollout status "$@" --timeout=5m >/dev/null 2>&1; then pass "$desc"; else bad "$desc"; fi
}
check_rollout "CoreDNS available"                       deployment/coredns
check_rollout "AWS Load Balancer Controller available"  deployment/aws-load-balancer-controller
check_rollout "Cluster Autoscaler available"            deployment -l app.kubernetes.io/instance=cluster-autoscaler
check_rollout "EBS CSI controller available"            deployment/ebs-csi-controller
check_rollout "VPC CNI (aws-node) rolled out"           daemonset/aws-node
check_rollout "Pod Identity agent rolled out"           daemonset/eks-pod-identity-agent

echo "== APIs and storage"
if [ "$(kubectl get apiservice v1beta1.metrics.k8s.io -o jsonpath='{.status.conditions[?(@.type=="Available")].status}')" = "True" ]; then
  pass "metrics API available"
else
  bad "metrics API (metrics-server) not available"
fi

default_sc=$(kubectl get storageclass -o jsonpath='{range .items[?(@.metadata.annotations.storageclass\.kubernetes\.io/is-default-class=="true")]}{.metadata.name}{"\n"}{end}')
if [ "$default_sc" = "gp3" ]; then pass "default StorageClass is gp3"; else bad "default StorageClass is '${default_sc:-none}', expected gp3"; fi

not_running=$(kubectl -n kube-system get pods --no-headers --field-selector=status.phase!=Running,status.phase!=Succeeded 2>/dev/null | wc -l | tr -d ' ')
if [ "$not_running" -eq 0 ]; then pass "all kube-system pods Running"; else bad "${not_running} kube-system pod(s) not Running"; kubectl -n kube-system get pods --field-selector=status.phase!=Running,status.phase!=Succeeded || true; fi

echo
if [ "$fail" -ne 0 ]; then echo "Smoke tests FAILED"; exit 1; fi
echo "Smoke tests passed"
