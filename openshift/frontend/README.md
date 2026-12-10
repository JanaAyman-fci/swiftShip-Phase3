# Frontend OpenShift Manifests (Frontend Member)

Place the OpenShift YAML manifests for the Angular + Nginx frontend here:

- `frontend-configmap.yaml` — `ConfigMap` (`PORT=8080`, `BACKEND_URL=http://swiftship-backend:8080`)
- `frontend-deployment.yaml` — `Deployment` for `swiftship-frontend`
- `frontend-service.yaml` — `ClusterIP` `Service` on port `8080`
- `frontend-route.yaml` — Public OpenShift `Route` (`route.openshift.io/v1`) exposing the application

> **Note for Backend integration:** The Frontend Nginx container proxies `/api/` to `BACKEND_URL` (`http://swiftship-backend:8080`). Once the Frontend `Route` URL is created, add it to `CORS_ORIGINS` in `openshift/backend-configmap.yaml`.
