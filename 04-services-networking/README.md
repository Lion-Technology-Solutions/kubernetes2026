# Lesson 4 · Services, networking and load balancers on Amazon EKS

LionTech Academy · Kubernetes: From Basics to Production · Tuesday 22 December 2026

On kubeadm a `type: LoadBalancer` Service stays `<pending>` forever: nothing can buy a load balancer.
On **Amazon EKS** the **AWS Load Balancer Controller** sees the Service, asks AWS for a **Network Load
Balancer**, and puts your **EC2 worker nodes** in its **target group**. Today you watch that happen, step by
step, from the VPC to the Pod, then route by URL path with an **Ingress** and an **Application Load Balancer**.

> **Hour 1** finishes Lesson 3 (deployment strategies, `../03-deployments-scaling`, labs 3–6) on the kubeadm
> cluster. Start `./deploy.sh` here **first**: EKS takes 15–20 minutes to build.

![Architecture: users → internet gateway → NLB → target group (EC2 nodes) → kube-proxy → Pods](docs/architecture.png)

## How a VPC works

![VPC: region, VPC, 2 Availability Zones, public and private subnets, internet gateway, route tables, NAT gateway, security groups](docs/vpc.png)

| Part | What it is | In our EKS lab |
|---|---|---|
| VPC + CIDR | your private network in AWS, an address range | `10.40.0.0/16` |
| Availability Zone | a separate data centre in the region | 2 AZs, so one failing does not stop the app |
| Subnet | a slice of the VPC in one AZ | 2 public subnets, `10.40.0.0/20` and `10.40.16.0/20` |
| Internet gateway | the VPC's door to the internet | 1 |
| Route table | where traffic goes (`0.0.0.0/0` → internet gateway or NAT) | public: `0.0.0.0/0` → internet gateway |
| NAT gateway | lets private subnets reach out, never in | none, to keep the lab cheap |
| Security group | a firewall on each server or load balancer | nodes accept NodePorts from inside the VPC |

A subnet is **public** because its route table sends `0.0.0.0/0` to the internet gateway, not because of its name.
Production EKS usually puts nodes in private subnets and only load balancers in public ones.

A request travels: internet gateway → route table → load balancer → security group → EC2 node → Pod.
If it is blocked, check them in that order ([diagram](docs/vpc-request-path.png)).

## How a load balancer is born: 5 phases

| Phase | What happens | Diagram |
|---|---|---|
| 1 | You apply a Service with `type: LoadBalancer`. It gets a ClusterIP and a NodePort (e.g. 31234). | [phase 1](docs/phase-1-apply-service.png) |
| 2 | The AWS Load Balancer Controller (a Pod in `kube-system`) sees it and calls the AWS ELB API. | [phase 2](docs/phase-2-controller.png) |
| 3 | AWS creates an internet-facing NLB in both public subnets, with a listener on port 80. | [phase 3](docs/phase-3-nlb-created.png) |
| 4 | Every EC2 worker node joins the target group on the NodePort; health checks hit `/readyz`. | [phase 4](docs/phase-4-target-group.png) |
| 5 | Browser → NLB :80 → a healthy node :31234 → kube-proxy → a ready frontend Pod :8080. | [phase 5](docs/phase-5-traffic.png) |

## What is in this folder

| File | What it does |
|---|---|
| `deploy.sh` | **one command**: Terraform (VPC + EKS), kubeconfig, Helm (AWS Load Balancer Controller), kubectl (the app) |
| `destroy.sh` | deletes the load balancers first, then the cluster and VPC |
| `show-load-balancers.sh` | the AWS side: each NLB/ALB, its listeners, target groups and targets (EC2 nodes or Pods) with health |
| `terraform/` | VPC 10.40.0.0/16, 2 public subnets in 2 AZs, internet gateway, EKS cluster, 2 × t3.medium nodes, add-ons, the controller's IAM role (Pod Identity) |
| `templates/10-lthms.yaml` | the hospital app, version 2.0.0, 2 replicas per service |
| `templates/20-services.yaml` | internal Services, all `ClusterIP` |
| `templates/30-frontend-loadbalancer.yaml` | **the load balancer**: `type: LoadBalancer`, NLB, **instance** targets (EC2 nodes) |
| `templates/40-ingress-alb.yaml` | an Ingress: one ALB, `/api/patients` → patient-service, `/` → frontend |
| `templates/41-ingress-canary.yaml` | canary: an ALB sends 90% to blue (v1.0.0) and 10% to green (v2.0.0) |
| `templates/examples/50-loadbalancer-ip-targets.yaml` | the same NLB with **ip** targets (Pods), to compare |

No Ansible this time: EKS installs and runs the control plane for us. Terraform creates **no** load
balancer: Kubernetes asks for one when you apply a Service.

**Cost while it runs:** about 0.30 USD per hour (EKS 0.10 + 2 × t3.medium + each load balancer).
Always finish with `./destroy.sh`.

## Before you start

- Tools: `terraform`, `aws` (signed in), `kubectl`, **`helm`** (new). Run `../install-tools.sh` to install Helm.
- Images `1.0.0` and `2.0.0` on Docker Hub (Lesson 3). If not: `../lthms/build-push.sh -u <user> -t 1.0.0` and `-t 2.0.0`.

## Lab

### 1 · Create the cluster (start this at the beginning of class)

```bash
cd kubernetes2026 && git pull
cd 04-services-networking
./deploy.sh -u <your-dockerhub-user>       # 15-20 minutes
export KUBECONFIG=$PWD/kubeconfig
kubectl config set-context --current --namespace=lthms
```

`deploy.sh` runs 7 steps: tools → images → your IP → **Terraform** (VPC, subnets, EKS, nodes) → kubeconfig →
**Helm** (AWS Load Balancer Controller) → **kubectl** (the app, ClusterIP only).

### 2 · Explore the network

```bash
kubectl get nodes -o wide          # 2 EC2 nodes, one per Availability Zone, IPs 10.40.x.y
kubectl get pods -o wide           # Pod IPs are VPC addresses too (VPC CNI)
kubectl get svc                    # all ClusterIP: no way in from the internet yet
kubectl -n kube-system get pods    # aws-node (VPC CNI), coredns, kube-proxy, aws-load-balancer-controller
```

In the AWS console (your region): **VPC** → `lthms-<name>-vpc`, its 2 public subnets and the internet gateway;
**EC2 → Instances** → the 2 worker nodes. Compare their instance IDs with `kubectl get nodes -o wide`.

### 3 · Create the load balancer (Service type LoadBalancer)

```bash
kubectl apply -f manifests/30-frontend-loadbalancer.yaml
kubectl get svc frontend-public -w             # EXTERNAL-IP: <pending> → k8s-lthms-frontend-....elb.<region>.amazonaws.com
kubectl describe svc frontend-public           # Events: "Successfully reconciled"
./show-load-balancers.sh
```

You should see:

```
NETWORK load balancer k8s-lthms-frontend-1a2b3c4d5e  (active)
  listener: TCP :80
  target group k8s-lthms-frontend-9f8e7d6c5b  (targets: instance, port 31234, health check /readyz)
      i-0abc12345def0001     :31234  us-east-1a   healthy    10.40.3.17 (EC2 node)
      i-0def67890abc0002     :31234  us-east-1b   healthy    10.40.21.9 (EC2 node)
```

Open `http://<EXTERNAL-IP>` (the name can take 1–2 more minutes to resolve): the green LTHMS 2.0.0.
In the console: **EC2 → Load Balancers** (your NLB, its listener) and **EC2 → Target Groups → Targets**
(your 2 nodes, *healthy*). The NodePort is in `kubectl get svc frontend-public` (`80:31234/TCP`).

Watch the targets follow the cluster:

```bash
aws eks update-nodegroup-config --cluster-name lthms-<name> --nodegroup-name workers \
  --scaling-config minSize=1,maxSize=4,desiredSize=3 --region <region>
./show-load-balancers.sh                        # a few minutes later: 3 nodes in the target group
```

Compare with **ip** targets (Pods instead of nodes):

```bash
kubectl apply -f manifests/examples/50-loadbalancer-ip-targets.yaml
./show-load-balancers.sh                        # the new target group lists Pod IPs
kubectl delete -f manifests/examples/50-loadbalancer-ip-targets.yaml
```

Delete the Service and the NLB disappears with it:

```bash
kubectl delete -f manifests/30-frontend-loadbalancer.yaml
./show-load-balancers.sh                        # gone (after about a minute)
```

### 4 · Routing by path: Ingress + ALB

```bash
kubectl apply -f manifests/40-ingress-alb.yaml
kubectl get ingress lthms -w                    # ADDRESS = k8s-lthms-lthms-....elb.amazonaws.com
ALB=$(kubectl get ingress lthms -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
curl -sI http://$ALB/api/patients | grep -i x-served-by     # patient-xxxxx: straight to a patient Pod
curl -sI http://$ALB/             | grep -i x-served-by     # frontend-xxxxx
./show-load-balancers.sh                        # APPLICATION load balancer, 2 target groups, Pod IPs
```

![Ingress path routing](docs/ingress-path-routing.png)

### 5 · Canary with ALB weights

```bash
kubectl apply -f manifests/41-ingress-canary.yaml
CANARY=$(kubectl get ingress lthms-canary -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
for i in $(seq 20); do curl -s http://$CANARY/info | grep -o '"version": "[^"]*"'; done | sort | uniq -c
#   18 "version": "1.0.0"
#    2 "version": "2.0.0"
```

Change the weights in `templates/41-ingress-canary.yaml` to 50/50, re-render (`../lthms/render-manifests.sh`),
apply and test again. Then 0/100: the release is complete.

### 6 · Clean up (always)

```bash
./destroy.sh
```

It deletes Ingresses and LoadBalancer Services first (the controller removes the NLBs, ALBs and target
groups), waits until AWS shows no load balancer in your VPC, then runs `terraform destroy`.
Check **EC2 → Load Balancers** and **Target Groups**: empty.

## Networking commands

| Command | What it shows |
|---|---|
| `kubectl get svc -o wide` | type, ClusterIP, EXTERNAL-IP, ports (`80:31234/TCP` = port:NodePort) |
| `kubectl get endpointslices -l kubernetes.io/service-name=frontend` | the Pod IPs behind a Service |
| `kubectl describe svc frontend-public` | Events from the load balancer controller |
| `kubectl get ingress` / `kubectl describe ingress lthms` | the ALB's name, rules and backends |
| `kubectl -n kube-system logs deploy/aws-load-balancer-controller --tail=30` | what the controller asked AWS for, and any error |
| `kubectl run net --rm -it --image=busybox:1.37 --restart=Never -- sh` | a shell inside the cluster: `nslookup patient-service`, `wget -qO- patient-service:8080/info` |
| `./show-load-balancers.sh` | the AWS side: load balancers, listeners, target groups, targets and health |

## If something goes wrong

| Symptom | Fix |
|---|---|
| `deploy.sh`: helm not found | `../install-tools.sh` (installs Helm), or `brew install helm` |
| `kubectl`: timeout / forbidden | Your IP changed: run `./deploy.sh` again (it updates the allowed IP). Check `export KUBECONFIG=$PWD/kubeconfig`. |
| EXTERNAL-IP stays `<pending>` | `kubectl describe svc frontend-public` and the controller logs. Is the controller Running in `kube-system`? |
| Targets `unhealthy` | `kubectl get pods`: are the frontend Pods Ready? The health check uses `/readyz`. |
| The DNS name does not open yet | New load balancers take 1–3 minutes to be reachable. Try again. |
| `ImagePullBackOff` | Tags 1.0.0 / 2.0.0 not on Docker Hub, or the repository is private (make it public). |
| `destroy.sh` stuck on the VPC | A load balancer is still there: EC2 → Load Balancers, delete the `k8s-...` one, run `./destroy.sh` again. |

**Next lesson:** ConfigMaps and Secrets.
