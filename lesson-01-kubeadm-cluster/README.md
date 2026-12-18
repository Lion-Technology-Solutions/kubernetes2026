# Lesson 1 · Build a kubeadm cluster on AWS

LionTech Academy · **Kubernetes: From Basics to Production** · Lesson 1 (Mon 14 Dec 2026)

One script creates three Ubuntu servers on AWS and turns them into a working Kubernetes cluster:

| Node | Role | Size |
|---|---|---|
| `control-plane` | API server, etcd, scheduler, controller manager | t3.medium (2 vCPU, 4 GiB) |
| `worker-1`, `worker-2` | Run your Pods | t3.medium |

```
startup.sh ──► Terraform ──► 3 EC2 servers + VPC + firewall + SSH key
                   │
                   └──► writes ansible/inventory.ini  (static inventory, generated)
startup.sh ──► Ansible  ──► containerd · kubeadm · kubelet · kubectl on every node
                         ──► kubeadm init on the control plane + Calico network
                         ──► kubeadm join on the workers
                         ──► kubeconfig saved to this folder for your laptop
destroy.sh ──► Terraform destroy ──► everything deleted, charges stop
```

## Prerequisites (install once)

Full step-by-step guide: [../PREREQUISITES.md](../PREREQUISITES.md). Quick route from the repo root: `./install-tools.sh`, then `aws configure`, then `./install-tools.sh --check`.

| Tool | Check | Install |
|---|---|---|
| AWS account + AWS CLI v2 | `aws sts get-caller-identity` | https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html, then `aws configure` |
| Terraform ≥ 1.6 | `terraform version` | https://developer.hashicorp.com/terraform/install |
| Ansible (ansible-core ≥ 2.15) | `ansible-playbook --version` | `python3 -m pip install --user ansible` |
| kubectl | `kubectl version --client` | https://kubernetes.io/docs/tasks/tools/ |

Windows students: run everything inside **WSL 2 (Ubuntu)**. Ansible does not run on Windows directly.

Your AWS user needs permission to create EC2 instances, VPCs, security groups and key pairs.

## Start the cluster (about 10–12 minutes)

```bash
git clone https://github.com/Lion-Technology-Solutions/kubernetes2026.git
cd kubernetes2026/lesson-01-kubeadm-cluster
./startup.sh -n yourname          # -r us-east-2 to pick another region
```

When it finishes:

```bash
export KUBECONFIG=$PWD/kubeconfig
kubectl get nodes -o wide
kubectl get pods -A
```

You should see three nodes in `Ready` state.

## Opening apps on the nodes' IPs (NodePort)

A **NodePort** Service opens the same port (30000–32767) on **every** node, so an app answers on the
public IP of the control plane and of each worker. The firewall already allows these ports.

| Who can open the app | Start the cluster with |
|---|---|
| Only you (default) | `./startup.sh -n yourname` |
| Anyone, e.g. the whole class watching the demo | `./startup.sh -n yourname -o` |

Running `./startup.sh` again with or without `-o` just updates the firewall. To list every node's URL
and check that the app answers:

```bash
./app-urls.sh                      # LionTech Health frontend: namespace lthms, NodePort 30080
./app-urls.sh -n dev -s web        # any other NodePort Service
```

Plain kubeadm has no AWS load balancer integration, so a `LoadBalancer` Service stays
`EXTERNAL-IP <pending>` here: use NodePort on kubeadm, LoadBalancer on EKS (Lesson 11).

## Stop paying: destroy the cluster

```bash
./destroy.sh
```

Type `destroy` to confirm. Terraform deletes the servers, disks, network and SSH key, and the script removes the local kubeconfig and inventory.

**Cost:** about **US$0.14 per hour** while the cluster runs (3 × t3.medium + disks in us-east-1). Always run `./destroy.sh` at the end of the lab. A cluster left running all week costs about US$24.

## Running the steps by hand (what the script does)

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # set allowed_cidr to your IP/32
terraform init
terraform apply                                # writes ../ansible/inventory.ini
cd ../ansible
cat inventory.ini                              # the generated static inventory
ansible-playbook site.yml                      # builds the cluster
```

## Lab tasks

1. **Explore the nodes.** `kubectl get nodes -o wide` — note the roles, versions, internal IPs and container runtime.
2. **Find the control plane.** `kubectl get pods -n kube-system -o wide` — find the API server, etcd, scheduler, controller manager, kube-proxy and CoreDNS. Which node runs each one?
3. **SSH to the control plane** (command printed by `startup.sh`) and look at the static Pod manifests: `ls /etc/kubernetes/manifests`.
4. **Check the runtime.** On any node: `sudo crictl ps` — these are the containers containerd runs for Kubernetes.
5. **Contexts.** `kubectl config get-contexts`, `kubectl config current-context` (should be `liontech-lesson1`), `kubectl config view --minify`.
6. **First workload.** `kubectl create deployment hello --image=nginx --replicas=3` then `kubectl get pods -o wide`. Which workers did the scheduler pick?
7. **Clean up the workload.** `kubectl delete deployment hello`.
8. **Destroy the cluster.** `./destroy.sh`.

## Troubleshooting

| Problem | Fix |
|---|---|
| `aws` says credentials not found | Run `aws configure` with your access key, secret and region. |
| Ansible cannot connect (timeout) | Your public IP changed (new Wi-Fi?). Run `./startup.sh` again: it updates the firewall and continues. |
| `kubectl` times out | Same cause as above: re-run `./startup.sh`. |
| Nodes stay `NotReady` | Calico is still starting. Wait 2 minutes, then `kubectl get pods -n calico-system`. |
| `Permission denied (publickey)` | Use the key Terraform made: `ansible/lt-k8s-<name>.pem`. |

## Files

```
lesson-01-kubeadm-cluster/
├── startup.sh            # one command: Terraform + Ansible + kubeconfig
├── destroy.sh            # one command: delete everything
├── app-urls.sh           # every node's public URL for a NodePort app, and whether it answers
├── terraform/
│   ├── versions.tf       # Terraform and provider versions
│   ├── variables.tf      # region, name, your IP, who can open NodePorts, sizes, worker count
│   ├── main.tf           # VPC, subnet, security group, SSH key, EC2 nodes, inventory file
│   ├── inventory.tftpl   # template for the static Ansible inventory
│   └── outputs.tf        # IPs, app URLs, SSH command, next step
└── ansible/
    ├── ansible.cfg
    ├── site.yml          # the playbook you run
    ├── group_vars/all.yml   # Kubernetes v1.37, Calico version, pod network
    └── roles/
        ├── common/       # swap off, kernel settings, containerd, kubeadm, kubelet, kubectl
        ├── control_plane/  # kubeadm init, kubectl for ubuntu, Calico, join command
        ├── workers/      # kubeadm join
        └── kubeconfig/   # wait for Ready, label workers, save kubeconfig on your laptop
```

Versions: Kubernetes **v1.37** (pkgs.k8s.io), containerd 2.x, Calico **v3.30.3**, Ubuntu **24.04 LTS**. To change them, edit `ansible/group_vars/all.yml`.
