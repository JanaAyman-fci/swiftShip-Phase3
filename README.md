# SwiftShip – Phase 3: OpenShift Backend Deployment

This repository contains the **Golang Backend** and **OpenShift / Kubernetes YAML manifests** for deploying the SwiftShip Package Tracking API on Red Hat OpenShift, including **Source-to-Image (S2I)** build configuration.

---

## Repository Structure

```text
.
├── Backend/                         # Go (Gin) REST API prepared for OpenShift
│   ├── .s2i/environment             # S2I build environment variables (GO111MODULE, CGO_ENABLED)
│   ├── Containerfile                # Multi-stage container build (non-root, group-0 OpenShift compatible)
│   ├── main.go                      # Gin server with /api/health, /api/ready, PORT & CORS_ORIGINS support
│   ├── database.go                  # MySQL connection pool with retry logic & env/secret support
│   ├── go.mod / go.sum              # Go module dependencies
│   └── ...                          # handlers, middleware, migrations, models, routes, utils
├── Database/                        # MySQL 8.0 schema/seed (init.sql) + Containerfile
├── Frontend/                        # Angular 19 app + unprivileged nginx Containerfile
├── scripts/                         # Helper & integration test scripts
├── secrets.example/                 # Example secret templates
└── openshift/
    ├── backend-configmap.yaml       # Backend ConfigMap (DB_HOST, DB_PORT, DB_NAME, PORT, GIN_MODE, CORS_ORIGINS)
    ├── backend-secret.yaml          # Backend Secret (DB_USER, DB_PASSWORD, JWT_SECRET)
    ├── backend-deployment.yaml      # Backend Deployment (probes, resources, securityContext)
    ├── backend-service.yaml         # Backend ClusterIP Service on port 8080
    ├── backend-route.yaml           # Backend OpenShift Route with edge TLS termination
    ├── s2i/                         # Bonus 1: Backend Source-to-Image (S2I)
    │   ├── backend-imagestream.yaml # OpenShift ImageStream for swiftship-backend
    │   ├── backend-buildconfig.yaml # S2I BuildConfig using openshift/golang:latest
    │   ├── s2i-commands.sh          # Bash script for S2I + OC CLI deployment
    │   └── s2i-commands.ps1         # PowerShell script for S2I + OC CLI deployment
    ├── database/                    # Database Member: MySQL PVC, Secret, Deployment, Service
    ├── frontend/                    # Frontend Member: Angular ConfigMap, Deployment, Service, Route
    └── pipeline/                    # Bonus 2 (Pipeline Member): OpenShift Tekton Pipeline & PipelineRun
```

---

## Required Tools

- **OpenShift CLI (`oc`)** — to log in, build, and deploy manifests to an OpenShift cluster (e.g., Red Hat OpenShift Developer Sandbox or OpenShift Local / CRC).
- **Git** — to manage and push source code for S2I builds.
- **Podman / Docker** *(optional, only for manual container image builds instead of S2I)*.
- **Go 1.27+** *(optional, for local compilation/testing)*.

---

## Kubernetes & OpenShift Objects Explained

1. **`ConfigMap` (`swiftship-backend-config`)**
   Stores non-sensitive configuration (`DB_HOST=swiftship-db`, `DB_PORT=3306`, `DB_NAME=swiftship`, `PORT=8080`, `GIN_MODE=release`, `CORS_ORIGINS`).
2. **`Secret` (`swiftship-backend-secret`)**
   Stores sensitive credentials (`DB_USER`, `DB_PASSWORD`, `JWT_SECRET`) injected via `envFrom`.
3. **`Deployment` (`swiftship-backend`)**
   Manages the backend pod lifecycle with `RollingUpdate` strategy, CPU/memory requests & limits, non-root `securityContext` compatible with OpenShift's `restricted` SCC, `livenessProbe` (`GET /api/health`), and `readinessProbe` (`GET /api/ready` which pings MySQL).
4. **`Service` (`swiftship-backend`)**
   Creates a stable internal `ClusterIP` DNS name (`swiftship-backend:8080`) routing traffic to pods matching `app: swiftship-backend`.
5. **`Route` (`swiftship-backend`)**
   An OpenShift-specific object (`route.openshift.io/v1`) that exposes the `swiftship-backend` Service publicly over HTTPS (`edge` TLS termination).
6. **`ImageStream` & `BuildConfig` (S2I Bonus)**
   `BuildConfig` (`type: Source`) pulls the Go source from GitHub (`contextDir: Backend`), compiles it using OpenShift's `openshift/golang:latest` builder image, and pushes the resulting container image into the internal `ImageStream` (`swiftship-backend:latest`).

---

## How to Deploy on OpenShift (`oc` CLI)

### Prerequisites
Log in to your OpenShift cluster and select your project:
```bash
oc login --token=<YOUR_TOKEN> --server=<YOUR_OPENSHIFT_API_URL>
oc project <YOUR_PROJECT_NAME>
```
Ensure your MySQL database service (`swiftship-db` on port `3306`, database `swiftship`) is running in the same project.

---

### Option 1 (Bonus): Source-to-Image (S2I) Deployment

1. **Apply configuration and S2I build manifests:**
   ```bash
   oc apply -f openshift/backend-configmap.yaml
   oc apply -f openshift/backend-secret.yaml
   oc apply -f openshift/s2i/backend-imagestream.yaml
   oc apply -f openshift/s2i/backend-buildconfig.yaml
   ```
2. **Trigger the S2I build from GitHub source:**
   ```bash
   oc start-build swiftship-backend-s2i --follow --wait
   ```
   *(Alternatively, using a single `oc new-build` command without YAML:)*
   ```bash
   oc new-build openshift/golang:latest~https://github.com/JanaAyman-fci/swiftShip-Phase3.git#main \
     --context-dir=Backend \
     --name=swiftship-backend
   ```
3. **Deploy the S2I image, Service, and Route:**
   ```bash
   NAMESPACE=$(oc project -q)
   sed "s|<NAMESPACE>|${NAMESPACE}|g" openshift/backend-deployment.yaml | oc apply -f -
   oc apply -f openshift/backend-service.yaml
   oc apply -f openshift/backend-route.yaml
   ```
   *(Or run the provided automation script: `bash openshift/s2i/s2i-commands.sh` or `powershell -File openshift/s2i/s2i-commands.ps1`.)*

---

### Option 2: Standard Container Image Deployment (`Containerfile`)

If you build and push the image to a container registry (e.g., Quay.io, Docker Hub, or GHCR):
```bash
podman build --format docker -t ghcr.io/<YOUR_USER>/swiftship-backend:latest ./Backend
podman push ghcr.io/<YOUR_USER>/swiftship-backend:latest
```
Update `image:` in `openshift/backend-deployment.yaml` to point to your pushed image, then apply:
```bash
oc apply -f openshift/backend-configmap.yaml
oc apply -f openshift/backend-secret.yaml
oc apply -f openshift/backend-deployment.yaml
oc apply -f openshift/backend-service.yaml
oc apply -f openshift/backend-route.yaml
```

---

## Verifying Deployment & Database Connectivity

1. **Check pod status and logs:**
   ```bash
   oc get pods -l app=swiftship-backend
   oc logs deployment/swiftship-backend
   ```
   Expected log line on successful DB connection:
   `✅ Connected to MySQL successfully!`

2. **Get the public Route URL:**
   ```bash
   oc get route swiftship-backend -o jsonpath='https://{.spec.host}{"\n"}'
   ```

3. **Test health and database readiness endpoints:**
   ```bash
   ROUTE_URL=$(oc get route swiftship-backend -o jsonpath='https://{.spec.host}')
   curl -s "${ROUTE_URL}/api/health"
   # {"message":"Delivery API is running"}

   curl -s "${ROUTE_URL}/api/ready"
   # {"database":"connected","status":"ready"}
   ```
