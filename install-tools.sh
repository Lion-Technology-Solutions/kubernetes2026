#!/usr/bin/env bash
# LionTech Academy - Kubernetes course
# Installs the lab tools: Git, Terraform, Ansible, kubectl and AWS CLI v2.
# Works on Ubuntu/Debian (including Windows WSL2 Ubuntu) and macOS (Homebrew).
#
#   ./install-tools.sh          install anything missing, then check everything
#   ./install-tools.sh --check  only check (installs nothing)
#
# Docker is not installed by this script: install Docker Desktop (macOS/Windows) or Docker Engine (Linux).
#
set -euo pipefail

K8S_MINOR="${K8S_MINOR:-v1.37}"
CHECK_ONLY=0
[ "${1:-}" = "--check" ] && CHECK_ONLY=1

have() { command -v "$1" >/dev/null 2>&1; }
say()  { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }

install_macos() {
  have brew || { echo "Install Homebrew first: https://brew.sh"; exit 1; }
  have git              || brew install git
  have terraform        || { brew tap hashicorp/tap; brew install hashicorp/tap/terraform; }
  have ansible-playbook || brew install ansible
  have kubectl          || brew install kubectl
  have aws              || brew install awscli
  have helm             || brew install helm
}

install_debian() {
  say "Base packages"
  sudo apt-get update -y
  sudo apt-get install -y ca-certificates curl gnupg unzip git python3 python3-pip \
       software-properties-common lsb-release
  sudo install -m 0755 -d /etc/apt/keyrings

  if ! have terraform; then
    say "Terraform (HashiCorp apt repository)"
    curl -fsSL https://apt.releases.hashicorp.com/gpg \
      | sudo gpg --dearmor --yes -o /etc/apt/keyrings/hashicorp.gpg
    echo "deb [signed-by=/etc/apt/keyrings/hashicorp.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" \
      | sudo tee /etc/apt/sources.list.d/hashicorp.list >/dev/null
    sudo apt-get update -y && sudo apt-get install -y terraform
  fi

  if ! have ansible-playbook; then
    say "Ansible"
    if grep -qi ubuntu /etc/os-release; then
      sudo add-apt-repository --yes --update ppa:ansible/ansible
      sudo apt-get install -y ansible
    else
      sudo apt-get install -y pipx
      pipx install --include-deps ansible
      pipx ensurepath
      export PATH="$HOME/.local/bin:$PATH"
    fi
  fi

  if ! have kubectl; then
    say "kubectl ${K8S_MINOR} (pkgs.k8s.io)"
    curl -fsSL "https://pkgs.k8s.io/core:/stable:/${K8S_MINOR}/deb/Release.key" \
      | sudo gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
    echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/${K8S_MINOR}/deb/ /" \
      | sudo tee /etc/apt/sources.list.d/kubernetes.list >/dev/null
    sudo apt-get update -y && sudo apt-get install -y kubectl
  fi

  if ! have aws; then
    say "AWS CLI v2"
    tmp="$(mktemp -d)"
    curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-$(uname -m).zip" -o "$tmp/awscliv2.zip"
    unzip -q "$tmp/awscliv2.zip" -d "$tmp"
    sudo "$tmp/aws/install" --update
    rm -rf "$tmp"
  fi

  if ! have helm; then
    say "Helm (Lesson 4: installs the AWS Load Balancer Controller)"
    curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
  fi
}

if [ "$CHECK_ONLY" -eq 0 ]; then
  case "$(uname -s)" in
    Darwin) install_macos ;;
    Linux)
      if [ -f /etc/debian_version ]; then install_debian
      else echo "Unsupported Linux. Install the tools by hand (see PREREQUISITES.md)."; exit 1; fi ;;
    *) echo "On Windows, run this inside WSL2 Ubuntu (see PREREQUISITES.md)."; exit 1 ;;
  esac
fi

say "Checking your tools"
fail=0
check() {
  local name="$1"; shift
  if have "$1"; then printf '  OK   %-10s %s\n' "$name" "$("$@" 2>/dev/null | head -1)"
  else printf '  MISSING %s\n' "$name"; fail=1; fi
}
check git       git --version
check terraform terraform version
check ansible   ansible-playbook --version
check kubectl   kubectl version --client
check aws       aws --version
check helm      helm version --short
check docker    docker --version
if have docker && ! docker info >/dev/null 2>&1; then echo "  NOTE docker is installed but not running: start Docker Desktop"; fi

say "Checking your AWS connection"
if have aws && aws sts get-caller-identity --query '[Account,Arn]' --output text 2>/dev/null; then
  echo "  OK   AWS credentials work (region: $(aws configure get region || echo 'not set'))"
else
  echo "  NOT CONNECTED  Run: aws configure   (see PREREQUISITES.md, step 4)"
  fail=1
fi

if [ "$fail" -eq 0 ]; then
  say "All set. Next: cd 01-kubeadm-cluster && ./startup.sh -n <yourname>"
else
  say "Fix the items above, then run ./install-tools.sh --check again."
  exit 1
fi
