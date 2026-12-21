# LionTech Health Management System (LTHMS)

The hospital application we run on Kubernetes in **every lesson** of the course. It is a set of small
microservices, so each Kubernetes feature has something real to work on.

```
                    browser
                       │  http://<node-ip>:30080
                ┌──────▼──────┐
                │  frontend   │  web app + API gateway (/api/... → the right service)
                └──────┬──────┘
   ┌───────────┬───────┼────────────┬─────────────┐
┌──▼───────┐ ┌─▼──────┐ ┌▼───────────┐ ┌▼─────────┐ ┌▼─────────┐
│ patient  │ │ doctor │ │appointment │ │ billing  │ │ pharmacy │
│ service  │ │service │ │  service   │ │ service  │ │ service  │
└──────────┘ └────────┘ └─┬───────┬──┘ └────┬─────┘ └────┬─────┘
                          │calls  │calls    │calls       │calls
                       patient  doctor   appointment   patient
```

| Service | What it does | Talks to |
|---|---|---|
| `frontend` | Dashboard, patients, doctors, appointments, billing, pharmacy and a **System** page that shows which Pod answered | every backend |
| `patient-service` | Patient records (MRN, contact, blood type, allergies) | — |
| `doctor-service` | Doctors, specialties, departments, availability | — |
| `appointment-service` | Book, check in, complete or cancel visits | patient, doctor |
| `billing-service` | Invoices and payments | appointment |
| `pharmacy-service` | Medicine stock, prescriptions, dispensing, low-stock alerts | patient |

Every service is Python (Flask + gunicorn) on port **8080** and has:

- `GET /healthz` liveness, `GET /readyz` readiness (the database answers), `GET /info` (Pod, node, namespace, version)
- JSON request logs on stdout (`kubectl logs`)
- a SQLite database file in `/data` by default, or PostgreSQL when `DATABASE_URL=postgresql://...` is set (Lesson 6)
- other services found by name: `PATIENT_SERVICE_URL` defaults to `http://patient-service:8080` (a Kubernetes Service name)

Frontend settings (handy for ConfigMaps in Lesson 5): `HOSPITAL_NAME`, `ENVIRONMENT`, `BANNER_MESSAGE`.

### Versions (Lesson 3)

The version is the image tag: `build-push.sh -t <tag>` bakes it in as `APP_VERSION`. Every response carries an
`X-App-Version` header, and `/info` returns it, so you can always tell which release answered.

| Version | What you see |
|---|---|
| Service | `1.0.0` | `2.0.0` (any 2.x) adds |
|---|---|---|
| frontend | navy theme, navy **v1.0.0** badge | **green** theme and badge, a "New in LTHMS 2.0" banner, a *What's new* column on System, and shows the fields below |
| patient-service | patient records | `age` on every patient |
| doctor-service | doctors and departments | `coverage` (% of a department's doctors available) |
| appointment-service | appointments | `duration_minutes` and `ends_at` |
| billing-service | invoices | `tax` (13% HST) and `total` |
| pharmacy-service | medicines and prescriptions | `reorder_quantity` on low-stock medicines |

Version 2 only **adds** fields: no database change and nothing removed. That is what lets v1 and v2 Pods
answer side by side during a rolling update. A v1 frontend simply ignores the new fields; a v2 frontend shows
them only when the service that answered is v2. The switch is one line in `common/lthms.py`: `V2 = MAJOR >= 2`.

Build both before Lesson 3: `./build-push.sh -u <user> -t 1.0.0` then `./build-push.sh -u <user> -t 2.0.0`.

## Run it on your laptop (Docker Compose)

```bash
cd lthms
docker compose up --build
# open http://localhost:8080      stop with Ctrl+C, then: docker compose down
```

## Build, tag and push every image: one command

```bash
cd lthms
./build-push.sh -u <your-dockerhub-user>               # Docker Hub + Amazon ECR
./build-push.sh -u <your-dockerhub-user> --no-ecr      # Docker Hub only
./build-push.sh --no-dockerhub                         # Amazon ECR only
./build-push.sh -u <user> -t 2.0.0                     # version 2 (Lesson 3 rolling updates, blue/green)
```

The script:

1. checks Docker, logs in to Docker Hub (use an access token) and to ECR, and creates the six ECR repositories if needed;
2. builds all six images for `linux/amd64` (the lab's EC2 servers, also from Apple Silicon Macs);
3. tags and pushes them:
   - `docker.io/<user>/lthms-<service>:<tag>`
   - `<account>.dkr.ecr.<region>.amazonaws.com/lthms-<service>:<tag>`
4. writes `.registry.env` and runs `./render-manifests.sh`, which turns every `NN-*/templates/*.yaml`
   into ready-to-apply `NN-*/manifests/*.yaml` with your image names.

Switch the manifests between registries at any time:

```bash
./render-manifests.sh dockerhub
./render-manifests.sh ecr && ./ecr-pull-secret.sh     # ECR is private: give the cluster a pull secret
```

## Start again from zero

Something went wrong with your images, or you want a clean run before class? Delete them and rebuild:

```bash
./fresh-start.sh -u <dockerhub-user>          # Docker Hub repositories + local images, cache and generated manifests
./fresh-start.sh -u <dockerhub-user> --ecr    # ...and the Amazon ECR repositories too
./fresh-start.sh --local-only                 # only this computer
./build-push.sh -u <dockerhub-user>           # then build and push again
```

Docker Hub deletion needs an access token with **Read, Write, Delete** permission
(hub.docker.com → Account settings → Personal access tokens). Paste it when asked, or set
`DOCKERHUB_TOKEN`; it is never saved. Pods already running keep working, but new Pods cannot pull
the images until you run `./build-push.sh` again.

When the course is over: `./cleanup-registries.sh` deletes the ECR repositories.
