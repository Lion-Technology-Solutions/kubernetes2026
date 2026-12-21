#!/usr/bin/env bash
# LionTech Academy · Kubernetes Lesson 4
# Delete everything deploy.sh created, in the right order:
#   1. Kubernetes objects that own AWS load balancers (Services of type LoadBalancer, Ingresses)
#      → the AWS Load Balancer Controller deletes the NLBs, ALBs and target groups
#   2. the EKS cluster, worker nodes, VPC and IAM roles (Terraform)
# Skipping step 1 leaves load balancers behind: they cost money and block deleting the VPC.
#
#   ./destroy.sh        # asks for confirmation
#   ./destroy.sh -y     # no question
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
assume_yes=false
[ "${1:-}" = "-y" ] && assume_yes=true

cd "$here/terraform"
if [ ! -f terraform.tfstate ] || ! terraform state list 2>/dev/null | grep -q .; then
  echo "Nothing to destroy: Terraform has no resources in this folder."
  exit 0
fi
region="$(terraform output -raw region 2>/dev/null || echo us-east-1)"
vpc_id="$(terraform output -raw vpc_id 2>/dev/null || true)"

echo "This deletes your Lesson 4 EKS cluster, its load balancers, nodes and VPC."
if ! $assume_yes; then
  read -r -p "Type 'destroy' to continue: " answer
  [ "$answer" = "destroy" ] || { echo "Cancelled. Nothing was deleted."; exit 1; }
fi

export KUBECONFIG="$here/kubeconfig"
if [ -f "$KUBECONFIG" ] && kubectl get nodes >/dev/null 2>&1; then
  printf '\n\033[1;34m==> Deleting Ingresses and LoadBalancer Services (the controller removes the AWS load balancers)\033[0m\n'
  kubectl delete ingress --all --all-namespaces --wait=true --timeout=180s || true
  kubectl get svc -A -o jsonpath='{range .items[?(@.spec.type=="LoadBalancer")]}{.metadata.namespace} {.metadata.name}{"\n"}{end}' \
    | while read -r ns name; do [ -n "$name" ] && kubectl delete svc "$name" -n "$ns" --wait=true --timeout=180s; done || true
  if [ -n "$vpc_id" ]; then
    for i in $(seq 1 30); do
      left="$(aws elbv2 describe-load-balancers --region "$region" \
        --query "length(LoadBalancers[?VpcId=='$vpc_id'])" --output text 2>/dev/null || echo 0)"
      [ "$left" = "0" ] && break
      echo "  waiting for $left load balancer(s) to be deleted..."; sleep 10
    done
  fi
else
  echo "Cluster not reachable: skipping the Kubernetes cleanup. Check the EC2 console → Load Balancers afterwards."
fi

printf '\n\033[1;34m==> Deleting the cluster, nodes and network with Terraform (about 10 minutes)\033[0m\n'
terraform destroy -input=false -auto-approve

rm -f "$here/kubeconfig"
printf '\n\033[1;32mAll Lesson 4 resources are deleted. AWS has stopped charging for this cluster.\033[0m\n'
echo "Tip: EC2 console → Load Balancers and Target Groups should be empty for this VPC."
