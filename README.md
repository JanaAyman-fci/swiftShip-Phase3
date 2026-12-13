
# SwiftShip – Phase 3: OpenShift Deployment & Integration

## 1. Project Overview

SwiftShip is a delivery management and shipment tracking application.

Phase 3 focuses on deploying the application developed in Phase 1 on Red Hat OpenShift and providing a public route through which users can access the running application.

### Live Application

https://swiftship-frontend-reem-youssef-dev.apps.rm3.7wse.p1.openshiftapps.com

### Technologies

- Frontend: Angular 19
- Backend: Golang (Gin Framework)
- Database: MySQL 8.0
- Containerization: Podman
- Deployment Platform: Red Hat OpenShift
- Build Automation: Source-to-Image (S2I)
- CI/CD: OpenShift Pipelines (Tekton)

## 2. System Architecture

```text
User Browser
     |
     v
Public HTTPS Route
     |
     v
Frontend Service (8080)
     |
     v
Frontend Pod (Angular / Nginx)
     |
     v
Backend Service (8080)
     |
     v
Backend Pod (Go / Gin)
     |
     v
Database Service (3306)
     |
     v
MySQL Pod
     |
     v
Persistent Volume Claim (1Gi)
```

All three application components are deployed within the same OpenShift namespace:

`reem-youssef-dev`

## 3. Required Tools

- Red Hat OpenShift account with access to a cluster.
- OpenShift Command Line Interface (OC CLI).
- Git.
- Web browser.
- OpenShift Pipelines (Tekton) installed on the cluster.
- Podman (optional for manual image builds).

## 4. Repository Structure

```text
swiftShip-Phase3/
├── Backend/
├── Frontend/
├── Database/
├── openshift/
│   ├── backend-configmap.yaml
│   ├── backend-secret.yaml
│   ├── backend-deployment.yaml
│   ├── backend-service.yaml
│   ├── backend-route.yaml
│   ├── database/
│   │   ├── database-configmap.yaml
│   │   ├── database-secret.yaml
│   │   ├── database-pvc.yaml
│   │   ├── database-service.yaml
│   │   └── database-deployment.yaml
│   ├── frontend/
│   │   ├── frontend-configmap.yaml
│   │   ├── frontend-deployment.yaml
│   │   ├── frontend-service.yaml
│   │   └── frontend-route.yaml
│   ├── s2i/
│   │   ├── backend-buildconfig.yaml
│   │   ├── backend-imagestream.yaml
│   │   ├── s2i-commands.ps1
│   │   └── s2i-commands.sh
│   └── pipeline/
│       ├── pipeline.yaml
│       └── pipelinerun.yaml
├── scripts/
├── secrets.example/
└── README.md
```

## 5. Kubernetes and OpenShift Objects

| Object | Purpose |
|---|---|
| Project / Namespace | Organizes application resources. |
| Pod | Runs one or more containers. |
| Deployment | Manages application pods and their lifecycle. |
| Service | Provides stable internal network access to pods. |
| ConfigMap | Stores non-sensitive configuration settings. |
| Secret | Provides sensitive configuration and credentials. |
| PersistentVolumeClaim | Provides persistent database storage. |
| Route | Exposes a service through an external URL. |
| BuildConfig | Defines the image build process. |
| ImageStream | Tracks container images and image tags. |
| Pipeline | Defines automated build and deployment tasks. |
| PipelineRun | Executes a specific pipeline. |
| TaskRun | Represents the execution of an individual task. |

## 6. OpenShift Setup

Clone the repository:

```bash
git clone https://github.com/JanaAyman-fci/swiftShip-Phase3.git
cd swiftShip-Phase3
```

Verify that the OpenShift CLI is installed:

```bash
oc version --client
```

Log in using the login command provided by the OpenShift web console:

```bash
oc login --token=<YOUR_TOKEN> --server=<YOUR_SERVER_URL>
```

Verify the connection:

```bash
oc whoami
oc projects
```

Select the project:

```bash
oc project reem-youssef-dev
```

Check available resources:

```bash
oc get resourcequota
```

### Configuration Notes

When deploying to a different namespace, update the image references in:

- openshift/backend-deployment.yaml
- openshift/frontend/frontend-deployment.yaml
- openshift/pipeline/pipeline.yaml

Update CORS_ORIGINS in the backend ConfigMap to match the actual frontend route URL.

Configure appropriate database credentials and JWT secrets before deployment. The backend and database credentials must match. Do not commit production credentials or access tokens to GitHub.

## 7. Database Deployment

The database uses an OpenShift-compatible MySQL 8.0 image:

```text
quay.io/sclorg/mysql-80-c9s:latest
```

Deploy the database resources:

```bash
oc apply -f openshift/database/database-configmap.yaml
oc apply -f openshift/database/database-secret.yaml
oc apply -f openshift/database/database-pvc.yaml
oc apply -f openshift/database/database-service.yaml
oc apply -f openshift/database/database-deployment.yaml
```

Verify the deployment:

```bash
oc get pods
oc get pvc
oc get svc
oc rollout status deployment/swiftship-db --timeout=180s
```

Database configuration:

- Service name: swiftship-db
- Port: 3306
- Database name: swiftship
- Persistent storage: 1Gi
- Access mode: ReadWriteOnce

The database initialization scripts create the required tables and seed data.

## 8. Backend Deployment – Source-to-Image (Bonus 1)

The backend image is built directly from the GitHub source code using OpenShift Source-to-Image.

Apply the backend configuration:

```bash
oc apply -f openshift/backend-configmap.yaml
oc apply -f openshift/backend-secret.yaml
```

Create the ImageStream and BuildConfig:

```bash
oc apply -f openshift/s2i/backend-imagestream.yaml
oc apply -f openshift/s2i/backend-buildconfig.yaml
```

Check the build status:

```bash
oc get builds
```

If no build has started automatically, start it manually:

```bash
oc start-build swiftship-backend-s2i --follow --wait
```

Verify the generated image:

```bash
oc get imagestreams
oc get builds
```

After the build completes successfully, deploy the backend:

```bash
oc apply -f openshift/backend-deployment.yaml
oc apply -f openshift/backend-service.yaml
```

Verify the backend:

```bash
oc get pods
oc logs deployment/swiftship-backend --tail=50
oc rollout status deployment/swiftship-backend --timeout=180s
```

Backend configuration:

- Service name: swiftship-backend
- Application port: 8080
- Database host: swiftship-db
- Database port: 3306
- Health endpoint: /api/health
- Readiness endpoint: /api/ready

### S2I Build Flow

```text
GitHub Source Code
        |
        v
Go Builder Image
        |
        v
Download Dependencies
        |
        v
Compile Backend
        |
        v
OpenShift Internal Registry
        |
        v
Backend Deployment
```

Result: S2I build completed successfully, and the backend pod is running.

## 9. Frontend Deployment – OpenShift Pipeline (Bonus 2)

The frontend is built and deployed using an OpenShift Tekton Pipeline.

Create the frontend resources:

```bash
oc apply -f openshift/frontend/frontend-configmap.yaml
oc apply -f openshift/frontend/frontend-service.yaml
oc apply -f openshift/frontend/frontend-deployment.yaml
```

The frontend deployment may temporarily report ImagePullBackOff before the pipeline builds its image.

Create the pipeline:

```bash
oc apply -f openshift/pipeline/pipeline.yaml
```

Verify the pipeline and its service account:

```bash
oc get pipelines.tekton.dev
oc get sa pipeline
```

Start the pipeline:

```bash
oc create -f openshift/pipeline/pipelinerun.yaml
```

Monitor execution:

```bash
oc get pipelineruns.tekton.dev
oc get taskruns.tekton.dev
oc get pods
```

### Pipeline Tasks

1. fetch-source: Clone the GitHub repository.
2. build-image: Build the frontend container image using Buildah and push it to the OpenShift internal registry.
3. deploy: Update the frontend deployment and verify its rollout.

### Pipeline Result

All three pipeline tasks completed successfully:

| Task | Result |
|---|---|
| fetch-source | Succeeded |
| build-image | Succeeded |
| deploy | Succeeded |

The PipelineRun completed with `Succeeded=True`.

## 10. Public Route

Create the frontend route:

```bash
oc apply -f openshift/frontend/frontend-route.yaml
```

Retrieve the public application URL:

```bash
oc get routes
```

The route uses edge TLS termination and redirects HTTP requests to HTTPS.

Application URL:

https://swiftship-frontend-reem-youssef-dev.apps.rm3.7wse.p1.openshiftapps.com

Update the backend CORS configuration using the actual frontend route URL, then apply the configuration:

```bash
oc apply -f openshift/backend-configmap.yaml
oc rollout restart deployment/swiftship-backend
oc rollout status deployment/swiftship-backend --timeout=180s
```

## 11. Integration Testing

Verify that all application components are running:

```bash
oc get pods
oc get svc
oc get routes
oc get pvc
```

Expected application components:

| Component | Status | Port |
|---|---|---|
| Frontend | Running | 8080 |
| Backend | Running | 8080 |
| Database | Running | 3306 |

The following functional tests were completed successfully:

- Accessing the application through the public HTTPS route.
- User authentication.
- Retrieving shipment records from the database.
- Creating a new shipment.
- Displaying the newly created shipment in the dashboard.
- Communication between the frontend, backend, and database.

## 12. Data Persistence Testing

A new shipment was created through the frontend.

The database deployment was restarted:

```bash
oc rollout restart deployment/swiftship-db
oc rollout status deployment/swiftship-db --timeout=180s
```

After the database pod was recreated, the application was refreshed.

The shipment count remained unchanged at five records, confirming that the database data persisted after pod recreation.

## 13. OpenShift GUI and CLI Equivalents

| GUI Operation | CLI Command |
|---|---|
| Select Project | oc project PROJECT_NAME |
| View Projects | oc projects |
| Create or Update Resources | oc apply -f file.yaml |
| View Pods | oc get pods |
| View Deployments | oc get deployments |
| View Services | oc get svc |
| View Routes | oc get routes |
| View Persistent Storage | oc get pvc |
| View ConfigMaps | oc get configmaps |
| View Secrets | oc get secrets |
| View Builds | oc get builds |
| View Pipelines | oc get pipelines.tekton.dev |
| Start Pipeline | oc create -f pipelinerun.yaml |
| View Logs | oc logs deployment/DEPLOYMENT_NAME |
| Restart Deployment | oc rollout restart deployment/DEPLOYMENT_NAME |
| Check Rollout | oc rollout status deployment/DEPLOYMENT_NAME |

## 14. Team Responsibilities

### Member 1 – Backend & S2I

- Backend deployment.
- Backend service and configuration.
- Source-to-Image build configuration.

### Member 2 – Frontend & Pipeline

- Frontend deployment.
- Frontend service and configuration.
- Tekton pipeline automation.

### Member 3 – Database & Infrastructure

- MySQL deployment.
- Persistent storage.
- Database services, ConfigMaps, and Secrets.

### Member 4 – Integration & Documentation

- OpenShift project setup.
- Integration of all application components.
- Namespace and image registry configuration.
- Public frontend route.
- End-to-end application testing.
- Data persistence verification.
- Final documentation and submission coordination.

## 15. Final Results

| Requirement | Result |
|---|---|
| Database Deployment | Completed |
| Backend Deployment | Completed |
| Frontend Deployment | Completed |
| Public HTTPS Route | Completed |
| Application Integration | Tested Successfully |
| Data Persistence | Tested Successfully |
| OpenShift CLI Deployment | Completed |
| Source-to-Image – Bonus 1 | Completed |
| OpenShift Pipeline – Bonus 2 | Completed |

SwiftShip has been successfully deployed on OpenShift with a public application route, persistent database storage, and automated image build and deployment processes.

## 16. Repository

https://github.com/JanaAyman-fci/swiftShip-Phase3
