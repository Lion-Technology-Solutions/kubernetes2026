#!/usr/bin/env bash
# LionTech Academy · Kubernetes Lesson 4 · Services, networking and load balancers on EKS
# One command: create the VPC and the EKS cluster (Terraform), install the AWS Load Balancer
# Controller (Helm), and deploy the hospital app (kubectl). About 15-20 minutes.
#
#   ./deploy.sh -u <dockerhub-user>          # first time on this computer
#   ./deploy.sh                              # uses the registry saved by ../lthms/build-push.sh
#   ./deploy.sh -n jdoe -r us-east-2         # choose the name in AWS resource names, and the region
#   ./deploy.sh -L                           # also create the load balancer (30-frontend-loadbalancer.yaml)
#
# The load balancer is NOT created by Terraform. It appears when you apply a Service of
# type LoadBalancer: kubectl apply -f manifests/30-frontend-loadbalancer.yaml
#
# Costs money while it runs (EKS ~0.10 USD/h + 2 t3.medium + load balancers).
# When you finish: ./destroy.sh
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
lthms="$here/../lthms"
student="$(echo "${USER:-student}" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9-' | cut -c1-20)"
region="us-east-1"
nodes=2
hub_user=""
with_lb=false

while getopts "n:r:w:u:Lh" opt; do
  case "$opt" in
    n) student="$OPTARG" ;;
    r) region="$OPTARG" ;;
    w) nodes="$OPTARG" ;;
    u) hub_user="$OPTARG" ;;
    L) with_lb=true ;;
    h) sed -n '2,16p' "$0"; exit 0 ;;
    *) exit 1 ;;
  esac
done
[ ${#student} -ge 2 ] || student="student"

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
fail() { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

step "1/7 Checking your tools"
for tool in terraform aws kubectl helm curl; do
  command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed. Run ../install-tools.sh"
done
aws sts get-caller-identity --query Arn --output text >/dev/null 2>&1 \
  || fail "The AWS CLI is not signed in. Run: aws configure"
echo "AWS identity: $(aws sts get-caller-identity --query Arn --output text)"

step "2/7 Images for the hospital app"
if [ -n "$hub_user" ] && [ ! -f "$lthms/.registry.env" ]; then
  printf 'TAG=2.0.0\nREGION=%s\nDOCKERHUB_REGISTRY=docker.io/%s\nECR_REGISTRY=\n' "$region" "$hub_user" > "$lthms/.registry.env"
fi
[ -f "$lthms/.registry.env" ] || fail "No image registry yet. Run ./deploy.sh -u <dockerhub-user> (images 1.0.0 and 2.0.0 must be on Docker Hub, see Lesson 3)."
"$lthms/render-manifests.sh" dockerhub | tail -1

step "3/7 Your public IP (only this IP can use kubectl on the cluster)"
my_ip="$(curl -fsS https://checkip.amazonaws.com | tr -d '[:space:]')"
[ -n "$my_ip" ] || fail "Could not detect your public IP."
echo "Your IP: $my_ip"

cd "$here/terraform"
cat > terraform.tfvars <<VARS
region       = "$region"
student_name = "$student"
allowed_cidr = "$my_ip/32"
node_count   = $nodes
VARS

step "4/7 Creating the VPC, subnets and EKS cluster with Terraform (15-20 minutes: a good time for the slides)"
terraform init -input=false -upgrade >/dev/null
terraform apply -input=false -auto-approve
cluster="$(terraform output -raw cluster_name)"
vpc_id="$(terraform output -raw vpc_id)"
chart="$(terraform output -raw lb_controller_chart_version)"

step "5/7 kubeconfig for kubectl"
aws eks update-kubeconfig --name "$cluster" --region "$region" --kubeconfig "$here/kubeconfig" --alias "$cluster" >/dev/null
export KUBECONFIG="$here/kubeconfig"
kubectl wait --for=condition=Ready nodes --all --timeout=300s
kubectl get nodes -o wide

step "6/7 Installing the AWS Load Balancer Controller (it creates NLBs and ALBs for us)"
helm repo add eks https://aws.github.io/eks-charts >/dev/null 2>&1 || true
helm repo update eks >/dev/null
helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  --namespace kube-system --version "$chart" \
  --set clusterName="$cluster" --set region="$region" --set vpcId="$vpc_id" \
  --set serviceAccount.create=true --set serviceAccount.name=aws-load-balancer-controller \
  --wait --timeout 5m
kubectl -n kube-system get deployment aws-load-balancer-controller

step "7/7 Deploying the hospital app (internal Services only, no load balancer yet)"
kubectl apply -f "$here/manifests/00-namespace.yaml"
kubectl apply -f "$here/manifests/20-services.yaml" -f "$here/manifests/10-lthms.yaml"
kubectl -n lthms rollout status deployment/frontend --timeout=300s
kubectl -n lthms get deploy,svc

if $with_lb; then
  kubectl apply -f "$here/manifests/30-frontend-loadbalancer.yaml"
fi

printf '\n\033[1;32mYour EKS cluster is ready.\033[0m\n'
cat <<NEXT
  export KUBECONFIG=$here/kubeconfig
  kubectl config set-context --current --namespace=lthms

Next (README step 3): create the load balancer by applying a Service of type LoadBalancer
  kubectl apply -f manifests/30-frontend-loadbalancer.yaml
  kubectl get svc frontend-public -w          # EXTERNAL-IP = the NLB's DNS name

When you finish: ./destroy.sh   (deletes the load balancers first, then the cluster)
NEXT
