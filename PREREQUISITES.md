# Prerequisites — set up before Lesson 1

LionTech Academy · Kubernetes: From Basics to Production

Do this **before** class. It takes about 30–45 minutes. At the end, `./install-tools.sh --check` must say **All set**.

## What you need

| Item | Why | How to check |
|---|---|---|
| A computer: macOS, Linux, or Windows 10/11 with **WSL2 Ubuntu** | Ansible does not run natively on Windows | — |
| A **GitHub account** and **Git** | You clone the lab code from this repository | `git --version` |
| An **AWS account** with billing enabled | The lab cluster runs on 3 EC2 servers | `aws sts get-caller-identity` |
| **Terraform** ≥ 1.6 | Creates the servers, network and SSH key | `terraform version` |
| **Ansible** (ansible-core ≥ 2.15) | Installs Kubernetes on the servers | `ansible-playbook --version` |
| **kubectl** v1.37 | Talks to your cluster | `kubectl version --client` |
| **AWS CLI v2** | Gives Terraform your AWS credentials | `aws --version` |
| **Helm** v3 or newer | Lesson 4: installs the AWS Load Balancer Controller on EKS | `helm version` |
| **Docker Desktop** (or Docker Engine with buildx) | Builds the hospital app images from Lesson 2 | `docker buildx version` |
| A free **Docker Hub** account and access token | Public image registry from Lesson 2 | hub.docker.com |

## Step 1 · Windows only: install WSL2 Ubuntu

Open PowerShell **as Administrator**:

```powershell
wsl --install -d Ubuntu-24.04
```

Restart, open **Ubuntu** from the Start menu, create a Linux user, and do every step below inside Ubuntu.

## Step 2 · Get the repository

```bash
git config --global user.name  "Your Name"
git config --global user.email "you@example.com"
git clone https://github.com/Lion-Technology-Solutions/kubernetes2026.git
cd kubernetes2026
```

## Step 3 · Install Terraform, Ansible, kubectl and the AWS CLI

One script does it all (Ubuntu/Debian/WSL2 uses apt; macOS uses Homebrew):

```bash
chmod +x install-tools.sh
./install-tools.sh
```

<details>
<summary>Prefer to install by hand?</summary>

**macOS (Homebrew)**

```bash
brew tap hashicorp/tap && brew install hashicorp/tap/terraform
brew install ansible kubectl awscli git
```

**Ubuntu / WSL2**

```bash
# Terraform
curl -fsSL https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/hashicorp.gpg
echo "deb [signed-by=/etc/apt/keyrings/hashicorp.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt update && sudo apt install -y terraform

# Ansible
sudo add-apt-repository --yes --update ppa:ansible/ansible
sudo apt install -y ansible

# kubectl v1.37
curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.37/deb/Release.key | sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.37/deb/ /" | sudo tee /etc/apt/sources.list.d/kubernetes.list
sudo apt update && sudo apt install -y kubectl

# AWS CLI v2
curl "https://awscli.amazonaws.com/awscli-exe-linux-$(uname -m).zip" -o awscliv2.zip
unzip awscliv2.zip && sudo ./aws/install
```
</details>

## Step 3b · Docker and Docker Hub (needed from Lesson 2)

- **macOS / Windows:** install Docker Desktop from docker.com and start it. On Windows, turn on *Settings → Resources → WSL integration* for Ubuntu.
- **Linux:** install Docker Engine (docs.docker.com/engine/install) and add yourself to the `docker` group.
- Create a free account at hub.docker.com, then *Account settings → Personal access tokens → Generate* (Read & Write). You paste this token when `docker login` asks for a password.

Check: `docker buildx version` and `docker run --rm hello-world`.

## Step 4 · Connect to your AWS account

Never use the root user for labs.

1. Sign in to the AWS console → **IAM** → **Users** → **Create user** (for example `k8s-lab`).
2. Attach the policies **AmazonEC2FullAccess** (EC2, VPC, security groups and key pairs: the Lesson 1 cluster) and **AmazonEC2ContainerRegistryFullAccess** (Amazon ECR, where you push the hospital app images from Lesson 2).
3. Open the user → **Security credentials** → **Create access key** → *Command Line Interface (CLI)*. Copy the key ID and secret; never commit them to Git or share them.
4. On your computer:

```bash
aws configure
#   AWS Access Key ID:     <paste>
#   AWS Secret Access Key: <paste>
#   Default region name:   us-east-1
#   Default output format: json

aws sts get-caller-identity   # shows your account number and user ARN
```

If your company uses AWS IAM Identity Center (SSO), run `aws configure sso` instead, then `export AWS_PROFILE=<profile>`.

5. **Set a budget alert** (Billing → Budgets → *Zero spend* or *Monthly cost budget*, e.g. US$10) so you get an email before costs surprise you.

## Step 5 · Check everything

```bash
./install-tools.sh --check
```

You should see `OK` for git, terraform, ansible, kubectl, aws and your AWS connection, then **All set**.

## In class

```bash
cd 01-kubeadm-cluster
./startup.sh -n yourname     # builds the 3-node cluster (~10–12 min)
./destroy.sh                 # ALWAYS run at the end of the lab
```

The cluster costs about **US$0.14 per hour** while it runs. `destroy.sh` removes everything.
