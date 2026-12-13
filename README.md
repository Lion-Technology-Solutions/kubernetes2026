# Kubernetes: From Basics to Production · 2026

LionTech Academy · 14 Dec 2026 – 20 Jan 2027 · Mondays and Tuesdays, 1:00–3:00 PM EST

Lab code for each lesson of the course.

**Before Lesson 1:** follow [PREREQUISITES.md](PREREQUISITES.md) — GitHub, Terraform, Ansible, kubectl, AWS CLI and a working AWS connection. `./install-tools.sh` installs the tools and `./install-tools.sh --check` confirms you are ready.

| Lesson | Folder | What you build |
|---|---|---|
| 1 · Why Kubernetes, and how a cluster works | [`lesson-01-kubeadm-cluster`](lesson-01-kubeadm-cluster/) | A 3-node kubeadm cluster on AWS with Terraform and Ansible |

Every lab that creates cloud resources has a `startup.sh` and a `destroy.sh`. **Always run `destroy.sh` when you finish** so you only pay while you practise.
