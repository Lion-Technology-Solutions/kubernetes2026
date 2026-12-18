# Lesson 2 · Pods, Services, namespaces, YAML and kubectl

LionTech Academy · Kubernetes: From Basics to Production · Tuesday 15 December 2026

Today you build the **LionTech Health Management System** (`../lthms`), push its images to
**Docker Hub** and **Amazon ECR**, and run it on your cluster with hand-written YAML: a namespace,
six Pods and six Services. Every later lesson upgrades the same app (Deployments, Ingress,
ConfigMaps, StatefulSets, DaemonSets, Helm, EKS).

```
your laptop ── ./build-push.sh ──► Docker Hub / ECR ──► kubelet pulls ──► Pods in namespace lthms
                                                                            ▲
browser ── http://<node-ip>:30080 ── NodePort Service "frontend" ───────────┘
frontend Pod ── http://patient-service:8080 ── ClusterIP Service ──► patient Pod
```

## What you need

Everything from Lesson 1, plus:

| | Check | Why |
|---|---|---|
| Docker Desktop (or Docker Engine + buildx) | `docker buildx version` | builds the images |
| A free Docker Hub account + access token | hub.docker.com → Account settings → Personal access tokens | public registry |
| ECR permission on your AWS user: **AmazonEC2ContainerRegistryFullAccess** | `aws ecr describe-repositories` | private registry |

## The files

| File | What it creates |
|---|---|
| `templates/00-namespace.yaml` | namespace `lthms` |
| `templates/10-frontend-pod.yaml` | the `frontend` Pod (commented line by line) |
| `templates/11-backend-pods.yaml` | five backend Pods in one file (`---` separates objects) |
| `templates/20-services.yaml` | five ClusterIP Services + NodePort `frontend` on port **30080** |
| `templates/examples/30-toolbox-pod.yaml` | busybox Pod to test DNS and Services from inside |
| `templates/examples/31-sidecar-pod.yaml` | two containers in one Pod sharing `localhost` |
| `templates/examples/32-dev-namespace.yaml` | the same names in a second namespace |

`templates/` hold `__REGISTRY__` and `__TAG__` placeholders. `../lthms/build-push.sh` writes the real
files into `manifests/` with **your** image names. Always apply from `manifests/`.

## Lab

### 0 · Start your cluster first (it takes about 10 minutes)

```bash
cd kubernetes2026/lesson-01-kubeadm-cluster
./startup.sh -n yourname
export KUBECONFIG=$PWD/kubeconfig
```

Leave it running and continue in a second terminal.

### 1 · Run the app with Docker Compose (optional, 5 minutes)

```bash
cd kubernetes2026/lthms
docker compose up --build        # http://localhost:8080, then Ctrl+C and: docker compose down
```

### 2 · Build, tag and push all six images

```bash
cd kubernetes2026/lthms
./build-push.sh -u <your-dockerhub-user>          # Docker Hub + ECR
ls ../lesson-02-pods-services/manifests           # generated for you
```

Check: Docker Hub shows six `lthms-*` repositories; in AWS,
`aws ecr list-images --repository-name lthms-frontend` shows tag `1.0.0`.

### 3 · Read the YAML

```bash
cd ../lesson-02-pods-services
cat manifests/10-frontend-pod.yaml
kubectl explain pod.spec.containers
kubectl explain pod.spec.containers.ports --recursive | head -20
```

Every object has the same four parts: `apiVersion`, `kind`, `metadata`, `spec`.

### 4 · Create the namespace

```bash
kubectl apply -f manifests/00-namespace.yaml
kubectl get namespaces
kubectl config set-context --current --namespace=lthms     # now -n lthms is the default
```

### 5 · Your first Pod: the frontend

```bash
kubectl apply -f manifests/10-frontend-pod.yaml
kubectl get pods -o wide -w            # Ctrl+C when STATUS is Running
kubectl describe pod frontend          # read the Events at the bottom
kubectl logs frontend
kubectl exec -it frontend -- sh -c 'hostname; env | grep -E "POD_|NODE_"'
kubectl port-forward pod/frontend 8080:8080
```

Open http://localhost:8080. The pages say **patient-service is unavailable**: the backends do not exist yet.
That is expected. Stop the port-forward with Ctrl+C.

### 6 · The backends, labels and selectors

```bash
kubectl apply -f manifests/11-backend-pods.yaml
kubectl get pods --show-labels
kubectl get pods -l tier=backend
kubectl get pods -l 'app in (patient,doctor)' -L team
kubectl label pod billing on-call=yes
kubectl get pods -l on-call=yes
```

### 7 · Services: stable names for Pods

```bash
kubectl apply -f manifests/20-services.yaml
kubectl get services
kubectl get endpointslices
kubectl describe service patient-service      # Endpoints = the patient Pod's IP
```

The `frontend` Service is a **NodePort**: Kubernetes opens port 30080 on every node, so the app answers
on the public IP of **any** server in the cluster. List them and check each one:

```bash
../lesson-01-kubeadm-cluster/app-urls.sh
```

```
NODE            URL                                CHECK
control-plane   http://54.x.x.10:30080             OK
worker-1        http://3.x.x.21:30080              OK
worker-2        http://3.x.x.22:30080              OK
```

Open any of them in your browser. Every page now works. Open **System**: each row shows the Pod,
node and IP that answered through its Service. Book an appointment: the appointment-service calls
patient-service and doctor-service by their Service names.

### 8 · Look inside the cluster network

```bash
kubectl apply -f manifests/examples/30-toolbox-pod.yaml
kubectl exec -it toolbox -- sh
  nslookup patient-service
  wget -qO- http://patient-service:8080/info
  wget -qO- http://appointment-service.lthms.svc.cluster.local:8080/api/appointments/stats
  exit
```

### 9 · Two containers, one Pod

```bash
kubectl apply -f manifests/examples/31-sidecar-pod.yaml
kubectl get pod frontend-with-sidecar                 # READY 2/2
kubectl logs frontend-with-sidecar -c health-checker
```

### 10 · Namespaces keep names apart

```bash
kubectl apply -f manifests/examples/32-dev-namespace.yaml
kubectl get pods -A -l app=patient
kubectl exec -it toolbox -- wget -qO- http://patient-service.lthms-dev:8080/info
```

### 11 · A Pod on its own does not come back

```bash
kubectl delete pod patient
kubectl get pods                       # patient is gone for good; the app shows patient-service unavailable
kubectl apply -f manifests/11-backend-pods.yaml     # you have to recreate it yourself
```

Bare Pods are not self-healing. **Lesson 3** replaces them with Deployments.

### 12 · Imperative commands that write YAML for you

```bash
kubectl run quick --image=busybox:1.37 --restart=Never --dry-run=client -o yaml -- sleep 60
kubectl create service clusterip demo --tcp=80:8080 --dry-run=client -o yaml
```

### 13 · Clean up (always)

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace lthms lthms-dev
cd ../lesson-01-kubeadm-cluster && ./destroy.sh
```

Keep your images in Docker Hub and ECR: later lessons use them. ECR storage for these images costs a few cents a month.

## If something goes wrong

| Symptom | Fix |
|---|---|
| `ErrImagePull` / `ImagePullBackOff` | `kubectl describe pod <name>`: wrong image name or tag? Re-run `../lthms/build-push.sh`. Private ECR? Run `../lthms/ecr-pull-secret.sh`. On Docker Hub, make the repositories public. |
| `exec format error` in logs | Image built for Apple Silicon (arm64). `build-push.sh` builds `linux/amd64` by default: rebuild with it. |
| Pod `Pending` | `kubectl describe pod`: nodes NotReady? Wait for Calico (`kubectl get pods -n calico-system`). |
| A page says *service unavailable* | That backend Pod or its Service is missing: `kubectl get pods,svc`. |
| Port 30080 does not open | Run `../lesson-01-kubeadm-cluster/app-urls.sh`. Use `http`, not `https`. Your IP may have changed: re-run `./startup.sh` in Lesson 1 to update the firewall (add `-o` to let the whole class open it). |
