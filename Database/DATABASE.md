
# SwiftShip - Database Container Documentation

## 1. Overview

The database service is containerized using Podman and MySQL 8.0.

The database supports the SwiftShip shipment and delivery
management system developed in Phase 1.

## 2. Database Structure

- users
- shipments
- shipment_history

The initialization script creates the database schema
and inserts sample data for development and testing.

## 3. Database Configuration

| Parameter | Value |
|---|---|
| Database Engine | MySQL 8.0 |
| Database Name | swiftship |
| Database User | swiftship |
| Container Name | swiftship-db |
| Database Host | database |
| Database Port | 3306 |
| Network | swiftship-net |
| Persistent Volume | db_data_clean |
| Storage Path | /var/lib/mysql |

## 4. Containerfile

The database image extends the official MySQL 8.0 image.

```dockerfile
FROM mysql:8.0

COPY init.sql /docker-entrypoint-initdb.d/init.sql

EXPOSE 3306
```

The initialization script runs automatically when MySQL
starts with an empty data directory.

No additional dependencies are installed.

## 5. Build Database Image

Run from the project root:

```bash
podman build -t swiftship-database:latest -f Database/Containerfile Database
```

Verify the image:

```bash
podman images
```

## 6. Podman Secrets

Database credentials are provided using Podman Secrets
instead of hard-coded passwords.

Create two local files outside the repository containing
separate database passwords without trailing newlines.

```bash
podman secret create db_root_password root-password.txt
podman secret create db_password user-password.txt
podman secret ls
```

Delete the temporary password files securely after creating
the secrets. Never commit passwords to GitHub.

## 7. Persistent Volume

Create a named volume:

```bash
podman volume create db_data_clean
podman volume ls
```

The volume is mounted at:

```text
/var/lib/mysql
```

This ensures that database data survives container
stopping, restarting, removal, and recreation.

## 8. Podman Network

```bash
podman network create swiftship-net
podman network ls
```

The database is accessible to other containers on the
same network using the hostname database.

## 9. Manual Database Deployment

```bash
podman run -d --name swiftship-db --network swiftship-net --network-alias database --secret db_root_password --secret db_password --env MYSQL_ROOT_PASSWORD_FILE=/run/secrets/db_root_password --env MYSQL_PASSWORD_FILE=/run/secrets/db_password --env MYSQL_DATABASE=swiftship --env MYSQL_USER=swiftship -v db_data_clean:/var/lib/mysql localhost/swiftship-database:latest
```

Verify container status:

```bash
podman ps -a
podman logs swiftship-db
```

## 10. Database Testing

Connect to MySQL:

```bash
podman exec -it swiftship-db mysql -u swiftship -p
```

Execute the following SQL queries:

```sql
USE swiftship;

SHOW TABLES;

SELECT COUNT(*) FROM users;

SELECT COUNT(*) FROM shipments;

SELECT COUNT(*) FROM shipment_history;
```

### Test Results

| Test | Expected | Actual | Result |
|---|---|---|---|
| Database Tables | 3 | 3 | Passed |
| Users | 5 | 5 | Passed |
| Shipments | 8 | 8 | Passed |
| Shipment History | 8 | 8 | Passed |
| Database Authentication | Successful | Successful | Passed |

## 11. Data Persistence Testing

A temporary table was created to verify data persistence.

```sql
CREATE TABLE persistence_test (
    id INT PRIMARY KEY,
    message VARCHAR(100)
);

INSERT INTO persistence_test
VALUES (1, 'data is saved');

SELECT * FROM persistence_test;
```

The database container was stopped and removed:

```bash
podman stop swiftship-db
podman rm swiftship-db
```

The container was recreated using the same persistent volume
and the manual deployment command in Section 9.

The test record remained available after container
recreation.

Result: PASSED.

## 12. Network Connection Testing

A temporary MySQL client container was used to verify
communication through the Podman network.

```bash
podman run --rm -it --network swiftship-net docker.io/library/mysql:8.0 mysql -h database -P 3306 -u swiftship -p
```

The client successfully connected to the database and
retrieved all eight sample shipments.

Result: PASSED.

## 13. Docker Hub Deployment

Login to Docker Hub:

```bash
podman login docker.io
```

Tag the database image:

```bash
podman tag localhost/swiftship-database:latest docker.io/reemyoussef/swiftship-database:latest
```

Push the image:

```bash
podman push docker.io/reemyoussef/swiftship-database:latest
```

Verify by pulling the published image:

```bash
podman pull docker.io/reemyoussef/swiftship-database:latest
```

Docker Hub Repository:

https://hub.docker.com/r/reemyoussef/swiftship-database

Image:

docker.io/reemyoussef/swiftship-database:latest

Push Result: PASSED.

Pull Result: PASSED.

## 14. Security and Best Practices

- Use the official MySQL base image.
- Avoid unnecessary dependencies.
- Use Podman Secrets for database credentials.
- Do not hard-code database passwords.
- Do not expose the database port unnecessarily.
- Use persistent volumes for database storage.
- Use an internal network for container communication.
- Keep temporary credential files outside the repository.

The initialization script includes demonstration accounts.
These accounts are intended for development and testing only.

The Docker Hub repository is public and accessible to all team members and evaluators without requiring authentication.

This image is intended for development and educational purposes only, as it contains demonstration accounts and sample data.

## 15. Implementation Status

| Requirement | Status |
|---|---|
| Database Containerfile | Completed |
| Database Initialization | Completed |
| Environment Variables | Completed |
| Podman Secrets | Completed |
| Persistent Storage | Completed |
| Database Testing | Passed |
| Data Persistence Testing | Passed |
| Network Connection Testing | Passed |
| Image Build | Completed |
| Image Tag | Completed |
| Docker Hub Push | Completed |
| Docker Hub Pull | Passed |

Full frontend-backend-database integration is handled
by the Deployment and Integration owner.
