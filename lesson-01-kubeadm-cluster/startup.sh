#!/usr/bin/env bash
# LionTech Academy · Kubernetes Lesson 1
# One command: create 3 AWS servers with Terraform, build a kubeadm cluster with Ansible,
# and save a kubeconfig so kubectl works from your laptop.
#
#   ./startup.sh                 # uses your login name as the student name
#   ./startup.sh -n jdoe         # choose the name used in AWS resource names
#   ./startup.sh -r us-east-2    # choose the AWS region
#   ./startup.sh -o              # open NodePort apps (30000-32767) to everyone, e.g. the whole class
#                                # (default: only your IP can open them)
#
# Apps published with a NodePort Service answer on EVERY node's public IP:
#   http://<control-plane-or-worker-public-ip>:30080   (run ./app-urls.sh to list and test them)
#
# When you finish the lab, run ./destroy.sh so AWS stops charging you.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
student="$(echo "${USER:-student}" | tr '[:upper:]' '[:lower:]' | tr -cd 'a-z0-9-' | cut -c1-20)"
region="us-east-1"
workers=2
nodeport_cidr=""

while getopts "n:r:w:oh" opt; do
  case "$opt" in
    n) student="$OPTARG" ;;
    r) region="$OPTARG" ;;
    w) workers="$OPTARG" ;;
    o) nodeport_cidr="0.0.0.0/0" ;;
    h) sed -n '2,17p' "$0"; exit 0 ;;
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
nodeport_cidr = "$nodeport_cidr"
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

  Your app (after Lesson 2 step 7), on every node through NodePort 30080:
$(cd "$here/terraform" && terraform output -json app_urls | tr -d '[]"' | tr ',' '\n' | sed 's/^/    /')
    Open to: $(cd "$here/terraform" && terraform output -raw nodeport_access)
    Check them any time with:  ./app-urls.sh

  Cost: about US\$0.14 per hour while the 3 servers run.
  When you finish the lab, run:  ./destroy.sh
DONE
