# Lesson 3 · Deployments and scaling

LionTech Academy · Kubernetes: From Basics to Production · Monday 21 December 2026

In Lesson 2 the hospital app ran as bare Pods: delete one and it was gone. Today every service becomes a
**Deployment**, you **scale** it by hand, and you release **LTHMS 2.0.0** three ways:
**rolling update**, **recreate** and **blue/green**. You also break a release on purpose and **roll it back**.

```
Deployment ──owns──► ReplicaSet (v1) ──owns──► Pod  Pod  Pod
     │
     └─ new image ──► ReplicaSet (v2) ──owns──► Pod  Pod  Pod      (the old ReplicaSet is kept for rollback)
```

You can see which version answered: **v1.0.0** is navy, **v2.0.0** is green with a "New in LTHMS 2.0" banner.

## What version 2 changes

Every service has new code in 2.0.0 (see `../lthms/README.md`, *Versions*):

| Page | v2 adds | Needs v2 of |
|---|---|---|
| Patients | **Age** column | frontend + patient-service |
| Doctors | **% coverage** on each department | frontend + doctor-service |
| Appointments | the visit's **end time** | frontend + appointment-service |
| Billing | **Tax (13%)** and **Total due** columns | frontend + billing-service |
| Pharmacy | **order N** next to low-stock medicines | frontend + pharmacy-service |
| System | **What's new** column with each service's release notes | frontend |

v2 only adds fields, so old and new Pods can run together. That is the rule that makes rolling updates safe.

## The files

| File | What it does |
|---|---|
| `templates/00-namespace.yaml` | namespace `lthms` (same as Lesson 2) |
| `templates/10-deployments-v1.yaml` | the 6 services as Deployments, version **1.0.0** (frontend and patient ×3, the rest ×2) |
| `templates/20-services.yaml` | the same Services as Lesson 2 (frontend on NodePort **30080**) |
| `templates/strategies/30-rolling-update-frontend-v2.yaml` | frontend → **2.0.0** with **RollingUpdate** (maxSurge 1, maxUnavailable 0) |
| `templates/strategies/31-recreate-billing-v2.yaml` | billing → **2.0.0** with **Recreate** |
| `templates/strategies/32-blue-green.yaml` | `lthms-web-blue` (1.0.0) + `lthms-web-green` (2.0.0) + Service `lthms-web` on NodePort **30081** → blue |
| `templates/strategies/33-blue-green-switch-to-green.yaml` | the same Service, selector `track: green`: the release |
| `templates/examples/40-replicaset.yaml` | a ReplicaSet on its own, to see what it does and what it does not do |
| `templates/examples/41-resize-pod.yaml` | bonus: resize a running Pod's CPU without a restart |
| `templates/statefulset/61-web-statefulset.yaml` | Part 2: a small StatefulSet `web` (3 Pods, headless Service, one disk each) |
| `templates/statefulset/62-postgres.yaml` | Part 2: PostgreSQL 17 as a StatefulSet + headless Service + Secret, for the hospital app |
| `watch-versions.sh` | asks the app twice a second which **version** and **Pod** answered |

As in Lesson 2, `templates/` hold `__REGISTRY__`. `../lthms/build-push.sh` writes the real files into
`manifests/`. Always apply from `manifests/`.

## Lab

### 0 · Start your cluster (about 10 minutes)

```bash
cd kubernetes2026
git pull
cd 01-kubeadm-cluster
./startup.sh -n yourname
export KUBECONFIG=$PWD/kubeconfig
```

### 1 · Build version 1.0.0 and version 2.0.0

The images from Lesson 2 work, but rebuild 1.0.0 so it has the new version badge:

```bash
cd ../lthms
./build-push.sh -u <your-dockerhub-user> -t 1.0.0      # add --no-ecr to save time today
./build-push.sh -u <your-dockerhub-user> -t 2.0.0
ls ../03-deployments-scaling/manifests ../03-deployments-scaling/manifests/strategies
```

Check: on Docker Hub each `lthms-*` repository now has the tags `1.0.0` and `2.0.0`.

### 2 · Remove last lesson's bare Pods

```bash
cd ../03-deployments-scaling
kubectl delete -f ../02-pods-services/manifests/ --recursive --ignore-not-found
kubectl get pods -A | grep lthms        # nothing left
```

### 3 · A ReplicaSet on its own

```bash
kubectl apply -f manifests/00-namespace.yaml
kubectl config set-context --current --namespace=lthms
kubectl apply -f manifests/examples/40-replicaset.yaml
kubectl get rs,pods -l app=patient-rs
kubectl delete pod <one-of-the-patient-rs-pods>
kubectl get pods -l app=patient-rs              # a new Pod already replaced it: self-healing
kubectl scale rs patient-rs --replicas=5
kubectl get pods -l app=patient-rs
```

Now change the image in the ReplicaSet and see what happens to the running Pods:

```bash
kubectl set image rs/patient-rs patient=busybox:1.37
kubectl get pods -l app=patient-rs -o custom-columns=POD:.metadata.name,IMAGE:.spec.containers[0].image
```

Every Pod still runs the old image. A ReplicaSet keeps a **count**; it never **updates** Pods. That is the
Deployment's job.

```bash
kubectl delete rs patient-rs
```

### 4 · The whole app as Deployments (v1.0.0)

```bash
kubectl apply -f manifests/20-services.yaml -f manifests/10-deployments-v1.yaml
kubectl get deployments
kubectl get rs
kubectl get pods -o wide
../01-kubeadm-cluster/app-urls.sh
```

Open the app: the badge at the top right says **v1.0.0**. Open **System**: refresh a few times and
watch the patient and frontend Pod names change: 3 replicas behind one Service.

Read the names: `frontend-6d9c7b9f6-x2kq4` = Deployment `frontend` + ReplicaSet hash `6d9c7b9f6` + Pod suffix.

```bash
kubectl describe deployment frontend          # StrategyType, RollingUpdateStrategy, Events
```

### 5 · Self-healing and scaling by hand

```bash
kubectl delete pod -l app=patient --wait=false
kubectl get pods -l app=patient -w           # 3 new Pods appear. Ctrl+C
```

Scale up, then down, three ways:

```bash
kubectl scale deployment patient --replicas=5                 # 1 · command
kubectl get endpointslices -l kubernetes.io/service-name=patient-service   # 5 endpoints
kubectl edit deployment patient                               # 2 · edit: change replicas to 4, save
# 3 · declarative (best): set replicas: 3 for patient in templates/10-deployments-v1.yaml, re-render, apply
kubectl scale deployment pharmacy --replicas=0                # the Pharmacy page: unavailable
kubectl scale deployment pharmacy --replicas=2                # back
```

Scaling never creates a new ReplicaSet: `kubectl get rs` shows the same names. Only a change to the Pod
**template** (image, env, labels...) creates a new ReplicaSet.

### 6 · Strategy 1 · Rolling update (frontend → 2.0.0)

Open **three terminals** (each with `export KUBECONFIG=...`):

```bash
# terminal 2
./watch-versions.sh
# terminal 3
kubectl get pods -l app=frontend -w
```

```bash
# terminal 1: release
kubectl apply -f manifests/strategies/30-rolling-update-frontend-v2.yaml
kubectl rollout status deployment/frontend
```

Watch terminal 2: **v1.0.0** and **v2.0.0** answer side by side, then only **v2.0.0**, and never "no answer".
Refresh the browser: the app turns **green** and **System** has a *What's new* column. Patients has no Age column
yet: the patient-service is still v1. Then:

```bash
kubectl get rs -l app=frontend               # old ReplicaSet scaled to 0, kept for rollback
kubectl rollout history deployment/frontend
```

Now the patient service, the imperative way:

```bash
IMG=$(kubectl get deploy patient -o jsonpath='{.spec.template.spec.containers[0].image}')
kubectl set image deployment/patient patient=${IMG%:*}:2.0.0
kubectl annotate deployment patient kubernetes.io/change-cause="v2.0.0: kubectl set image" --overwrite
kubectl rollout status deployment/patient
./watch-versions.sh -a                       # every service's version. Ctrl+C
```

Open **Patients**: the **Age** column appears, because the frontend and the patient-service are now both v2.
Release the other backends the same way and watch each page gain its new column.

### 7 · A bad release and a rollback

```bash
IMG=$(kubectl get deploy frontend -o jsonpath='{.spec.template.spec.containers[0].image}')
kubectl set image deployment/frontend frontend=${IMG%:*}:2.0.1      # this tag does not exist
kubectl rollout status deployment/frontend --timeout=60s             # it never finishes
kubectl get pods -l app=frontend             # 1 new Pod: ErrImagePull / ImagePullBackOff
```

The app still answers (terminal 2): with `maxUnavailable: 0` the old Pods keep running until a new one is ready.

```bash
kubectl rollout undo deployment/frontend                      # back to the previous revision (2.0.0)
kubectl rollout history deployment/frontend
kubectl rollout undo deployment/frontend --to-revision=1      # all the way back to 1.0.0
kubectl rollout status deployment/frontend
```

Pause and resume, to batch several changes into one rollout:

```bash
kubectl rollout pause deployment/frontend
kubectl set image deployment/frontend frontend=${IMG%:*}:2.0.0
kubectl set env deployment/frontend BANNER_MESSAGE="Version 2 is live"
kubectl rollout resume deployment/frontend    # one rollout with both changes
```

### 8 · Strategy 2 · Recreate (billing → 2.0.0)

```bash
# terminal 2
./watch-versions.sh -a
# terminal 3
kubectl get pods -l app=billing -w
# terminal 1
kubectl apply -f manifests/strategies/31-recreate-billing-v2.yaml
```

Both billing Pods stop **first** (`billing:down` in terminal 2, and the Billing page says
*billing-service is unavailable*), then the two v2 Pods start. Short downtime, but never two versions at once.
Open **Billing** again: the **Tax (13%)** and **Total due** columns are there.

### 9 · Strategy 3 · Blue/green (port 30081)

```bash
kubectl apply -f manifests/strategies/32-blue-green.yaml
kubectl get deploy,pods -l app=lthms-web -L track
./watch-versions.sh -s lthms-web             # terminal 2: only v1.0.0 (blue)
```

Open `http://<any-node-ip>:30081`: navy, v1.0.0. Test green privately before anyone sees it:

```bash
kubectl port-forward service/lthms-web-preview 8081:8080     # http://localhost:8081 is green. Ctrl+C
```

The release: one word in the Service selector.

```bash
kubectl apply -f manifests/strategies/33-blue-green-switch-to-green.yaml
kubectl describe service lthms-web | grep -i selector
```

Every request switches to **v2.0.0** at once. Something wrong? Roll back instantly:

```bash
kubectl patch service lthms-web -p '{"spec":{"selector":{"track":"blue"}}}'
```

When green is good, remove blue: `kubectl delete deployment lthms-web-blue`.

### 10 · Bonus · Resize a Pod in place (new in Kubernetes 1.35)

Scaling **out** adds Pods. Resizing **up** gives one Pod more CPU or memory, now without a restart:

```bash
kubectl apply -f manifests/examples/41-resize-pod.yaml
kubectl patch pod resize-demo --subresource resize \
  -p '{"spec":{"containers":[{"name":"app","resources":{"requests":{"cpu":"200m"},"limits":{"cpu":"400m"}}}]}}'
kubectl get pod resize-demo -o jsonpath='{.status.containerStatuses[0].resources}{"\n"}'
kubectl get pod resize-demo          # RESTARTS is still 0
kubectl delete pod resize-demo
```

## Part 2 · StatefulSets

A Deployment is for apps that forget. A **StatefulSet** is for apps that remember: each Pod keeps a fixed
name (`web-0`), a fixed DNS name (`web-0.web`), its own disk, and Pods start and stop in order.

### 12 · A StatefulSet step by step

**12.1 Storage.** A StatefulSet asks for a disk per Pod. Our kubeadm cluster has no storage yet, so install
the small `local-path` provisioner (it creates each disk as a folder on the node):

```bash
kubectl apply -f https://raw.githubusercontent.com/rancher/local-path-provisioner/v0.0.30/deploy/local-path-storage.yaml
kubectl get storageclass                       # local-path
kubectl -n local-path-storage get pods         # Running
```

**12.2 Create it and watch the order.**

```bash
kubectl get pods -l app=web -w                 # terminal 2
kubectl apply -f manifests/statefulset/61-web-statefulset.yaml
```

`web-0` starts first; `web-1` waits until `web-0` is Ready; then `web-2`. Then:

```bash
kubectl get sts web
kubectl get pvc                                # data-web-0, data-web-1, data-web-2: Bound
```

**12.3 Same name, same disk.**

```bash
kubectl exec web-1 -- cat /data/index.html     # "first started on web-1 at ..."
kubectl delete pod web-1
kubectl get pods -l app=web                    # web-1 is back: same name
kubectl exec web-1 -- cat /data/index.html     # the SAME time: its own disk came back
```

**12.4 Stable DNS.**

```bash
kubectl run dns --rm -it --image=busybox:1.37 --restart=Never -- sh
  nslookup web                 # headless: one address per Pod
  nslookup web-0.web           # exactly one Pod
  wget -qO- web-2.web:8080     # ask web-2 only
  exit
```

**12.5 Scale in order.**

```bash
kubectl scale sts web --replicas=5             # web-3, then web-4
kubectl scale sts web --replicas=2             # web-4, web-3, web-2 removed, highest first
kubectl get pvc                                # all 5 disks are still there
kubectl scale sts web --replicas=3             # web-2 comes back with its old disk
kubectl exec web-2 -- cat /data/index.html
```

**12.6 Delete: the data stays.**

```bash
kubectl delete -f manifests/statefulset/61-web-statefulset.yaml
kubectl get pvc                                # still there, by design
kubectl delete pvc -l app=web                  # now the data is really gone
```

### 13 · PostgreSQL for the hospital app

Until now each Pod kept its own small SQLite file: 3 patient Pods, 3 different lists. Now they share one
database that survives restarts.

```bash
kubectl apply -f manifests/statefulset/62-postgres.yaml
kubectl get pods -l app=postgres -w            # postgres-0 Running 1/1. Ctrl+C
kubectl get pvc data-postgres-0
```

Point every service at it (each Deployment does a rolling update):

```bash
kubectl set env deployment --all --from=secret/postgres --keys=DATABASE_URL
kubectl rollout status deployment/patient
```

Open the app:

- **System**: the *Database* column now says **postgresql** for every service.
- **Patients**: register a patient, then refresh many times: every patient Pod shows them.

The data survives the database Pod:

```bash
kubectl delete pod postgres-0
kubectl get pods -l app=postgres -w            # postgres-0 comes back, same disk
```

Refresh **Patients**: your patient is still there.

```bash
kubectl exec -it postgres-0 -- psql -U lthms -d lthms -c '\dt'                # the hospital's tables
kubectl exec -it postgres-0 -- psql -U lthms -d lthms -c 'SELECT mrn, first_name FROM patients;'
```

Going back to SQLite: `kubectl set env deployment --all DATABASE_URL-`

### StatefulSet commands

| Command | What it does |
|---|---|
| `kubectl get sts` | list StatefulSets |
| `kubectl describe sts <name>` | details and Events |
| `kubectl scale sts <name> --replicas=N` | add or remove Pods, in order |
| `kubectl rollout status / history / undo sts/<name>` | updates, one Pod at a time, highest number first |
| `kubectl get pvc` | the disks: `data-<name>-0`, `data-<name>-1` ... |
| `kubectl delete sts <name>` | Pods go, disks (PVCs) stay |
| `kubectl delete pvc -l app=<label>` | delete the data, on purpose |

### 14 · Clean up (always)

```bash
kubectl config set-context --current --namespace=default
kubectl delete namespace lthms
cd ../01-kubeadm-cluster && ./destroy.sh
```

## Which strategy when?

| Strategy | How | Downtime | Two versions at once | Rollback | Extra capacity |
|---|---|---|---|---|---|
| RollingUpdate | built in (default) | none | yes, briefly | `kubectl rollout undo` (gradual) | +maxSurge Pods |
| Recreate | built in | yes, short | never | redeploy old version | none |
| Blue/green | 2 Deployments + 1 Service | none | yes, but only one gets traffic | switch the selector back (instant) | double |

## If something goes wrong

| Symptom | Fix |
|---|---|
| `ImagePullBackOff` on 2.0.0 | Tag 2.0.0 not pushed: `../lthms/build-push.sh -u <user> -t 2.0.0`. On Docker Hub, the repositories must be public. |
| App never turns green | Browser cache: hard refresh (Ctrl+Shift+R). Check `kubectl get deploy frontend -o wide` shows `:2.0.0`. |
| `rollout status` waits forever | `kubectl describe pod` on the new Pod. Wrong tag? `kubectl rollout undo`. |
| `field is immutable` on apply | A Deployment's `selector` cannot change. Delete the Deployment and apply again. |
| watch-versions.sh: "no NodePort" | Apply `manifests/20-services.yaml` (or `32-blue-green.yaml` for `-s lthms-web`). |
| Port 30081 does not open | Lesson 1's firewall opens 30000–32767 to your IP. Re-run `../01-kubeadm-cluster/startup.sh` if your IP changed. |
| Data differs between refreshes | Each replica has its own small SQLite database. Step 13 moves the data to PostgreSQL. |
| PVC stays `Pending` | No StorageClass: do step 12.1. Check `kubectl get storageclass` shows `local-path`. |
| `postgres-0` restarts: "directory exists but is not empty" | `PGDATA` must be a sub-folder (it is in 62-postgres.yaml). Delete the PVC and apply again. |
| Services show "unavailable" after `set env` | `postgres-0` not Ready yet: `kubectl get pods -l app=postgres`. Wait for 1/1, then refresh. |

**Next lesson (Tuesday 22 December):** Services and networking: ClusterIP, NodePort and LoadBalancer in depth, DNS, and port-forward.
