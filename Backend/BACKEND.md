# SwiftShip – Backend Container Documentation
**Member 1 Deliverable**

---

## Overview

| Item | Detail |
|---|---|
| Language | Go 1.27 |
| Framework | Gin |
| Database driver | `go-sql-driver/mysql` |
| Auth | JWT (HS256 via `golang-jwt/jwt`) |
| Runtime image | `alpine:3.19` (~7 MB) |
| Exposed port | `8080` |

---

## Containerfile — Design Decisions

### Why Multi-Stage Build?

```
Stage 1 (builder): golang:1.22-alpine
        ↓  only the compiled binary crosses the boundary
Stage 2 (runtime): alpine:3.19
```

| Metric | Single-stage (golang) | Multi-stage (alpine) |
|---|---|---|
| Base image size | ~250 MB | ~7 MB |
| Final image size | ~350 MB | ~15 MB |
| Attack surface | Large (compiler, shell, Go SDK) | Minimal |

### Why `alpine:3.19` and not `scratch`?
- `scratch` has zero shell → no `wget` for the HEALTHCHECK command
- Alpine gives us `wget`, `ca-certificates`, and `tzdata` with only ~7 MB overhead

### Why `CGO_ENABLED=0`?
- Disables C bindings → produces a pure-Go static binary
- The binary runs on Alpine without needing `glibc` or `musl` compatibility layers

### Why `-ldflags="-s -w"`?
- `-s` strips the symbol table
- `-w` strips DWARF debug info
- Combined: ~30% smaller binary with no loss of functionality

---

## Environment Variables

| Variable | Required | Default | Description |
|---|---|---|---|
| `DB_HOST` | Yes* | `database` | MySQL container hostname |
| `DB_PORT` | No | `3306` | MySQL port |
| `DB_NAME` | Yes* | `swiftship` | Database name |
| `DB_USER` | Yes* | `swiftship` | Database user |
| `DB_PASSWORD` | Yes** | — | DB password (plain) |
| `DB_PASSWORD_FILE` | Yes** | — | Path to Podman secret file |
| `DB_DSN` | — | — | Full DSN (overrides all DB_* vars) |
| `JWT_SECRET` | Yes** | — | JWT signing key (plain) |
| `JWT_SECRET_FILE` | Yes** | — | Path to Podman secret file |
| `CORS_ORIGINS` | No | `http://localhost,...` | Comma-separated allowed origins |
| `GIN_MODE` | No | `release` | `release` or `debug` |

> \* Required when `DB_DSN` is not set  
> \*\* Provide either the plain variable OR the `_FILE` variant — never both

---

## Podman Secrets (Security)

Passwords are **never hard-coded** in the image or compose file.  
They are injected via Podman secrets and read from `/run/secrets/` at startup.

```
secret name        → mounted at
─────────────────────────────────────────────
db_password        → /run/secrets/db_password
jwt_secret         → /run/secrets/jwt_secret
```

`database.go` reads the file, trims whitespace, and exports the value as a
plain env var so the rest of the application uses `os.Getenv()` unchanged.

---

## Database Connection — Retry Logic

The backend retries the MySQL connection **10 times with a 3-second delay**
between attempts. This handles the race condition where the backend starts
before MySQL finishes initialising — a common issue in multi-container setups.

```
Attempt 1 … ❌ DB not ready – retrying in 3s
Attempt 2 … ❌ DB not ready – retrying in 3s
Attempt 3 … ✅ Connected to MySQL successfully!
```

---

## Build the Image

```bash
cd Package-Tracking-Phase2

podman build \
  -t swiftship-backend:latest \
  -f Backend/Containerfile \
  ./Backend
```

Verify the image was created:
```bash
podman images | grep swiftship-backend
```

---

## Run the Backend Standalone (for testing)

```bash
# 1. Create secrets
echo "SwiftShip#2026"                   | podman secret create db_password -
echo "super-long-jwt-secret-key-2026"   | podman secret create jwt_secret -

# 2. Create network (must match the DB container's network)
podman network create swiftship-net

# 3. Run (assumes database container is already running as swiftship-db)
podman run -d \
  --name swiftship-backend \
  --network swiftship-net \
  --secret db_password,type=mount,target=/run/secrets/db_password \
  --secret jwt_secret,type=mount,target=/run/secrets/jwt_secret \
  -e DB_HOST=swiftship-db \
  -e DB_PORT=3306 \
  -e DB_NAME=swiftship \
  -e DB_USER=swiftship \
  -e DB_PASSWORD_FILE=/run/secrets/db_password \
  -e JWT_SECRET_FILE=/run/secrets/jwt_secret \
  -e GIN_MODE=release \
  -e CORS_ORIGINS="http://localhost,http://localhost:80" \
  -p 8080:8080 \
  swiftship-backend:latest
```

Verify it is healthy:
```bash
curl http://localhost:8080/api/health
# → {"message":"Delivery API is running"}

podman inspect swiftship-backend --format '{{.State.Health.Status}}'
# → healthy
```

---

## Automated Standalone Test

```bash
bash Backend/test-backend.sh
```

The script:
1. Creates temp secrets, a network, and a volume
2. Builds the backend image from the `Containerfile`
3. Spins up a MySQL container and waits for it to be ready
4. Starts the backend container connected to it
5. Runs smoke tests against every key endpoint
6. Tears everything down on exit

---

## Tag and Push to Docker Hub

```bash
# Log in
podman login docker.io -u <your-dockerhub-username>

# Tag
podman tag swiftship-backend:latest <your-dockerhub-username>/swiftship-backend:latest
podman tag swiftship-backend:latest <your-dockerhub-username>/swiftship-backend:v2.0.0

# Push
podman push <your-dockerhub-username>/swiftship-backend:latest
podman push <your-dockerhub-username>/swiftship-backend:v2.0.0
```

Verify on Docker Hub:
```
https://hub.docker.com/r/<ganaayman2021>/swiftship-backend
```

---

## API Endpoints Summary

| Method | Path | Auth | Role | Description |
|---|---|---|---|---|
| GET | `/api/health` | ❌ | Any | Health check |
| POST | `/api/auth/register` | ❌ | — | Register new user |
| POST | `/api/auth/login` | ❌ | — | Login, returns JWT |
| GET | `/api/me` | ✅ | Any | Current user info |
| POST | `/api/shipments` | ✅ | customer | Create shipment |
| GET | `/api/shipments` | ✅ | customer | My shipments |
| GET | `/api/shipments/:id` | ✅ | customer | Shipment details |
| PATCH | `/api/shipments/:id/cancel` | ✅ | customer | Cancel shipment |
| GET | `/api/courier/shipments` | ✅ | courier | Assigned shipments |
| PATCH | `/api/courier/shipments/:id/status` | ✅ | courier | Update status |
| GET | `/api/admin/shipments` | ✅ | admin | All shipments |
| PATCH | `/api/admin/shipments/:id` | ✅ | admin | Update shipment |
| DELETE | `/api/admin/shipments/:id` | ✅ | admin | Delete shipment |
| PATCH | `/api/admin/shipments/:id/assign` | ✅ | admin | Assign courier |

---

## Security Checklist

- [x] Non-root user (`swiftship`) runs the binary
- [x] No passwords in the `Containerfile` or compose file
- [x] Secrets injected via Podman secrets (file mount)
- [x] Minimal runtime image (Alpine, not full Go SDK)
- [x] No source code in the final image
- [x] CGO disabled (no C library dependencies)
- [x] Debug symbols stripped from binary
- [x] GIN_MODE=release (no stack traces exposed to clients)
- [x] JWT tokens expire after 24 hours
- [x] Passwords stored as bcrypt hashes
