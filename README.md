# Kubernetes: From Basics to Production · 2026

LionTech Academy · 14 Dec 2026 – 20 Jan 2027 · Mondays and Tuesdays, 1:00–3:00 PM EST

Lab code for each lesson of the course.

**Before Lesson 1:** follow [PREREQUISITES.md](PREREQUISITES.md) — GitHub, Terraform, Ansible, kubectl, AWS CLI and a working AWS connection. `./install-tools.sh` installs the tools and `./install-tools.sh --check` confirms you are ready.

| Lesson | Folder | What you build |
|---|---|---|
| 1 · Why Kubernetes, and how a cluster works | [`01-kubeadm-cluster`](01-kubeadm-cluster/) | A 3-node kubeadm cluster on AWS with Terraform and Ansible |
| 2 · Pods, Services, namespaces, YAML and kubectl | [`02-pods-services`](02-pods-services/) | Build and push the hospital app, run it as Pods behind Services |
| 3 · Deployments, scaling and StatefulSets | [`03-deployments-scaling`](03-deployments-scaling/) | ReplicaSets, Deployments, scaling, releasing v2 (rolling update, recreate, blue/green), and PostgreSQL as a StatefulSet |
| 4 · Services, networking and load balancers | [`04-services-networking`](04-services-networking/) | An EKS cluster with one command; a LoadBalancer Service creates an NLB with the EC2 nodes as targets; Ingress + ALB path routing and canary |

**The course app:** [`lthms`](lthms/), the LionTech Health Management System: a frontend and five microservices (patients, doctors, appointments, billing, pharmacy). `lthms/build-push.sh` builds and pushes every image to Docker Hub and Amazon ECR and generates each lesson's manifests. Every lesson runs this same app.

Each lesson folder starts with its number, so `cd 01<Tab>` … `cd 04<Tab>` takes you straight there.

### Already cloned the repo before 18 Dec 2026?

The folders were renamed from `lesson-01-kubeadm-cluster` and `lesson-02-pods-services` to `01-kubeadm-cluster` and
`02-pods-services`. Your cluster's files (Terraform state, kubeconfig, SSH key, generated manifests) are not in Git,
so `git pull` leaves them in the old folders. Move them once:

```bash
cd ~/kubernetes2026
git pull
for old in lesson-01-kubeadm-cluster lesson-02-pods-services; do
  [ -d "$old" ] && cp -a "$old/." "${old#lesson-}/" && rm -rf "$old"
done
export KUBECONFIG=$PWD/01-kubeadm-cluster/kubeconfig
kubectl get nodes
```

Every lab that creates cloud resources has a `startup.sh` and a `destroy.sh`. **Always run `destroy.sh` when you finish** so you only pay while you practise.
