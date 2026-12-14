#!/usr/bin/env bash
# LionTech Academy · Kubernetes Lesson 1
# One command: create 3 AWS servers with Terraform, build a kubeadm cluster with Ansible,
# and save a kubeconfig so kubectl works from your laptop.
#
#   ./startup.sh                 # uses your login name as the student name
#   ./startup.sh -n jdoe         # choose the name used in AWS resource names
#   ./startup.sh -r us-east-2    # choose the AWS region
#
# When you finish the lab, run ./destroy.sh so AWS stops charging you.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
student="$(echo "${USER:-student}" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9-' | cut -c1-20)"
region="us-east-1"
workers=2

while getopts "n:r:w:h" opt; do
  case "$opt" in
    n) student="$OPTARG" ;;
    r) region="$OPTARG" ;;
    w) workers="$OPTARG" ;;
    h) sed -n '2,12p' "$0"; exit 0 ;;
    *) exit 1 ;;
  esac
done
[ ${#student} -ge 2 ] || student="student"

step() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
fail() { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

step "Checking your tools"
for tool in terraform ansible-playbook aws kubectl curl; do
  command -v "$tool" >/dev/null 2>&1 || fail "$tool is not installed. See README.md → Prerequisites."
done
aws sts get-caller-identity --query Account --output text >/dev/null 2>&1 \
  || fail "The AWS CLI is not signed in. Run: aws configure"

step "Finding your public IP (only this IP can reach the cluster)"
my_ip="$(curl -fsS https://checkip.amazonaws.com | tr -d '[:space:]')"
[ -n "$my_ip" ] || fail "Could not detect your public IP."
echo "Your IP: $my_ip"

cd "$here/terraform"
cat > terraform.tfvars <<VARS
region       = "$region"
student_name = "$student"
allowed_cidr = "$my_ip/32"
worker_count = $workers
VARS

step "Creating the servers with Terraform (about 2 minutes)"
terraform init -input=false -upgrade >/dev/null
terraform apply -input=false -auto-approve

step "Building the Kubernetes cluster with Ansible (about 8-10 minutes)"
cd "$here/ansible"
ansible-playbook site.yml

step "Your cluster is ready"
export KUBECONFIG="$here/kubeconfig"
kubectl get nodes -o wide
cat <<DONE

  Use it from this folder:
    export KUBECONFIG=$here/kubeconfig
    kubectl get nodes

  SSH into the control plane:
    $(cd "$here/terraform" && terraform output -raw ssh_control_plane)

  Cost: about US\$0.14 per hour while the 3 servers run.
  When you finish the lab, run:  ./destroy.sh
DONE
