# SwiftShip – Database OpenShift Manifests (Member 3)

This directory contains the OpenShift / Kubernetes YAML manifests for deploying **MySQL 8.0** (`swiftship-db`) with persistent storage, secrets, configuration, automatic schema/seed initialization (`Database/init.sql`), and internal service discovery.

---
## Manifests Overview (Deliverables Mapping)

| File | Deliverable Name | Kubernetes Object | Purpose |
|---|---|---|---|
| `database-pvc.yaml` | `mysql-pvc.yaml` | `PersistentVolumeClaim` (`swiftship-db-pvc`) | Requests `1Gi` of `ReadWriteOnce` storage for `/var/lib/mysql/data` |
| `database-secret.yaml` | `mysql-secret.yaml` | `Secret` (`swiftship-db-secret`) | Stores `MYSQL_USER`, `MYSQL_PASSWORD`, and `MYSQL_ROOT_PASSWORD` |
| `database-configmap.yaml` | `configmap.yaml` | `ConfigMap` (`swiftship-db-config`, `swiftship-db-init`) | Sets `MYSQL_DATABASE=swiftship`, MySQL tuning (`custom.cnf`), and first-boot initialization (`01-init.sh` + `init.sql`) |
| `database-deployment.yaml` | `mysql-deployment.yaml` | `Deployment` (`swiftship-db`) | Runs `quay.io/sclorg/mysql-80-c9s:latest` under OpenShift's `restricted-v2` SCC with `Recreate` strategy, probes, and resource limits |
| `database-service.yaml` | `mysql-service.yaml` | `Service` (`swiftship-db`) | Exposes port `3306` internally via `ClusterIP` DNS (`swiftship-db:3306`) |

---

## Key OpenShift Design Decisions

1. **OpenShift-Compatible Image (`quay.io/sclorg/mysql-80-c9s:latest`):**
   OpenShift's `restricted-v2` Security Context Constraint (SCC) runs pods under an arbitrary non-root UID and forbids privilege escalation. The Red Hat Software Collections (SCLorg) MySQL 8.0 image natively supports arbitrary UIDs without requiring `anyuid` SCC privileges.
2. **Automatic Schema & Seed Initialization (`init.sql`):**
   On first startup (when the PVC data directory `/var/lib/mysql/data` is empty), `sclorg/mysql-80-c9s` executes shell scripts in `/opt/app-root/src/mysql-init/`. The `swiftship-db-init` ConfigMap mounts `01-init.sh` and `init.sql` to create the `users`, `shipments`, and `shipment_history` tables and load the seeded development accounts and sample shipments. On subsequent pod restarts, existing PVC data is preserved and `01-init.sh` is skipped.
3. **`Recreate` Deployment Strategy:**
   Because the PVC uses `ReadWriteOnce` access mode, `strategy.type: Recreate` ensures the old pod terminates and releases the volume before a new pod mounts it.
4. **Backend Integration Contract:**
   `openshift/backend-configmap.yaml` and `openshift/backend-secret.yaml` connect to:
   - `DB_HOST`: `swiftship-db`
   - `DB_PORT`: `3306`
   - `DB_NAME`: `swiftship`
   - `DB_USER`: `swiftship`
   - `DB_PASSWORD`: `swiftship_db_password`

---

## Deploy MySQL on OpenShift (`oc` CLI)

1. **Log in and select your OpenShift project:**
   ```bash
   oc login --token=<YOUR_TOKEN> --server=<YOUR_OPENSHIFT_API_URL>
   oc project <YOUR_PROJECT_NAME>
   ```

2. **Apply all database manifests:**
   ```bash
   oc apply -f openshift/database/database-pvc.yaml
   oc apply -f openshift/database/database-secret.yaml
   oc apply -f openshift/database/database-configmap.yaml
   oc apply -f openshift/database/database-deployment.yaml
   oc apply -f openshift/database/database-service.yaml
   ```
   *(Or apply the whole directory at once: `oc apply -f openshift/database/`)*

3. **Wait for rollout and verify resources:**
   ```bash
   oc rollout status deployment/swiftship-db --timeout=180s
   oc get pvc swiftship-db-pvc
   oc get pods -l app=swiftship-db
   oc get svc swiftship-db
   oc logs deployment/swiftship-db
   ```

---

## Verify Database Schema, Connectivity & Data Persistence

### 1. Verify Tables and Seeded Data
```bash
DB_POD=$(oc get pod -l app=swiftship-db -o jsonpath='{.items[0].metadata.name}')
oc exec -it "$DB_POD" -- mysql -u swiftship -pswiftship_db_password swiftship -e "
  SHOW TABLES;
  SELECT COUNT(*) AS users_count FROM users;
  SELECT COUNT(*) AS shipments_count FROM shipments;
  SELECT COUNT(*) AS history_count FROM shipment_history;
"
```
Expected counts from `init.sql`: `users` = `5`, `shipments` = `8`, `shipment_history` = `8`.

### 2. Verify Data Persistence Across Pod Deletion
1. **Insert a persistence test record:**
   ```bash
   DB_POD=$(oc get pod -l app=swiftship-db -o jsonpath='{.items[0].metadata.name}')
   oc exec -it "$DB_POD" -- mysql -u swiftship -pswiftship_db_password swiftship -e "
     CREATE TABLE IF NOT EXISTS persistence_test (id INT PRIMARY KEY, note VARCHAR(100));
     INSERT INTO persistence_test (id, note) VALUES (1, 'persisted-across-pod-restart')
     ON DUPLICATE KEY UPDATE note=VALUES(note);
   "
   ```
2. **Delete the MySQL pod and wait for Deployment to recreate it:**
   ```bash
   oc delete pod "$DB_POD"
   oc rollout status deployment/swiftship-db --timeout=180s
   ```
3. **Query the new pod to confirm the record survived:**
   ```bash
   NEW_DB_POD=$(oc get pod -l app=swiftship-db -o jsonpath='{.items[0].metadata.name}')
   oc exec -it "$NEW_DB_POD" -- mysql -u swiftship -pswiftship_db_password swiftship -e "SELECT * FROM persistence_test;"
   ```
   *(Optional cleanup: `oc exec -it "$NEW_DB_POD" -- mysql -u swiftship -pswiftship_db_password swiftship -e "DROP TABLE persistence_test;"`)*

### 3. Verify Backend-to-Database Connectivity
Once the backend (`swiftship-backend`) is deployed (see the root `README.md`):
```bash
BACKEND_HOST=$(oc get route swiftship-backend -o jsonpath='{.spec.host}')
curl -s "https://${BACKEND_HOST}/api/ready"
# Expected: {"database":"connected","status":"ready"}

curl -s "https://${BACKEND_HOST}/api/track/SWIFT-DEV-001"
# Expected: JSON containing shipment SWIFT-DEV-001 from MySQL
```

### PowerShell Equivalent (`oc` on Windows)
```powershell
oc apply -f openshift/database/
oc rollout status deployment/swiftship-db --timeout=180s
$dbPod = (oc get pod -l app=swiftship-db -o jsonpath='{.items[0].metadata.name}').Trim()
oc exec $dbPod -- mysql -u swiftship -pswiftship_db_password swiftship -e "SHOW TABLES; SELECT COUNT(*) FROM users; SELECT COUNT(*) FROM shipments;"
```
