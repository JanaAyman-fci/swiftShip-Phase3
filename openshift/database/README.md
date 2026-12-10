# Database OpenShift Manifests (Database Member)

Place the OpenShift YAML manifests for the MySQL 8.0 database here:

- `database-pvc.yaml` — `PersistentVolumeClaim` for `/var/lib/mysql`
- `database-secret.yaml` — `Secret` for `MYSQL_ROOT_PASSWORD`, `MYSQL_DATABASE`, `MYSQL_USER`, `MYSQL_PASSWORD`
- `database-deployment.yaml` — `Deployment` for `swiftship-db`
- `database-service.yaml` — `ClusterIP` `Service` named `swiftship-db` on port `3306`

> **Note for Backend integration:** The Backend `ConfigMap` (`openshift/backend-configmap.yaml`) expects the Database `Service` to be named `swiftship-db` on port `3306` with database name `swiftship`.
