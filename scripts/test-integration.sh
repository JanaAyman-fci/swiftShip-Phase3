#!/usr/bin/env bash
# =============================================================
# SwiftShip – Full-Stack Integration Test Suite (Member 4)
# Verifies BOTH deployment approaches:
#   1. Approach 1: Manual Podman commands (without Compose)
#   2. Approach 2: Podman Compose (compose.yaml)
#
# Usage:
#   ./scripts/test-integration.sh [--manual-only | --compose-only]
# =============================================================
set -euo pipefail

RUN_MANUAL=true
RUN_COMPOSE=true
for arg in "$@"; do
  case "$arg" in
    --manual-only)  RUN_COMPOSE=false ;;
    --compose-only) RUN_MANUAL=false ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

PASS_COUNT=0
FAIL_COUNT=0

GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
pass() { PASS_COUNT=$((PASS_COUNT + 1)); echo -e "${GREEN}  [PASS]${NC} $*"; }
fail() { FAIL_COUNT=$((FAIL_COUNT + 1)); echo -e "${RED}  [FAIL]${NC} $*"; }
info() { echo -e "${YELLOW}  [INFO]${NC} $*"; }
sect() { echo -e "\n${CYAN}=== $* ===${NC}"; }

cleanup_manual() {
  podman rm -f swiftship-frontend swiftship-backend swiftship-db >/dev/null 2>&1 || true
  podman network rm swiftship-net >/dev/null 2>&1 || true
}

cleanup_compose() {
  if command -v podman-compose >/dev/null 2>&1; then
    podman-compose -f "$REPO_ROOT/compose.yaml" down -v >/dev/null 2>&1 || true
  else
    podman compose -f "$REPO_ROOT/compose.yaml" down -v >/dev/null 2>&1 || true
  fi
}

cleanup_all() {
  info "Cleaning up test containers..."
  cleanup_compose
  cleanup_manual
}
trap cleanup_all EXIT

# ── Preflight ─────────────────────────────────────────────────
sect "Preflight Checks"
if ! command -v podman >/dev/null 2>&1; then
  echo "podman CLI not found in PATH." >&2
  exit 1
fi
if ! podman info >/dev/null 2>&1; then
  echo "Cannot connect to Podman daemon/machine. Start Podman (e.g. 'podman machine start') and retry." >&2
  exit 1
fi
pass "Podman is reachable ($(podman --version))"

# Ensure secrets exist
"$SCRIPT_DIR/setup-secrets.sh"

# ── Shared Functional Verification ────────────────────────────
run_e2e_checks() {
  local label="$1"
  local base_url="http://localhost:8080"

  sect "Verifying Container Communication & Secrets ($label)"

  # 1. Secrets mounted & no plaintext password env vars
  if podman exec swiftship-backend sh -c 'test -s /run/secrets/db_password && test -s /run/secrets/jwt_secret'; then
    pass "[$label] Backend Podman secrets mounted at /run/secrets/"
  else
    fail "[$label] Backend Podman secrets missing"
  fi

  local backend_env
  backend_env="$(podman inspect swiftship-backend --format '{{json .Config.Env}}')"
  if echo "$backend_env" | grep -q 'DB_PASSWORD_FILE=/run/secrets/db_password' && ! echo "$backend_env" | grep -q '"DB_PASSWORD='; then
    pass "[$label] Backend uses DB_PASSWORD_FILE (no plaintext DB_PASSWORD env)"
  else
    fail "[$label] Backend env var secret check failed"
  fi

  # 2. Wait for frontend + backend health via nginx proxy
  info "Waiting for http://localhost:8080/api/health..."
  local ready=false
  for _ in $(seq 1 30); do
    if curl -fsS "$base_url/api/health" 2>/dev/null | grep -q "Delivery API is running"; then
      ready=true
      break
    fi
    sleep 2
  done
  if [[ "$ready" == "true" ]]; then
    pass "[$label] Frontend -> Backend proxy (/api/health -> 200 OK)"
  else
    fail "[$label] /api/health did not become ready in time"
    return 1
  fi

  # 3. Frontend SPA & Angular router fallback
  local root_code route_code
  root_code="$(curl -s -o /dev/null -w '%{http_code}' "$base_url/")"
  route_code="$(curl -s -o /dev/null -w '%{http_code}' "$base_url/login")"
  [[ "$root_code" == "200" ]]  && pass "[$label] GET / -> 200 OK"       || fail "[$label] GET / -> $root_code"
  [[ "$route_code" == "200" ]] && pass "[$label] GET /login -> 200 OK" || fail "[$label] GET /login -> $route_code"

  # 4. Seeded login via Frontend -> Backend -> MySQL
  local login_resp token
  login_resp="$(curl -sS -X POST "$base_url/api/auth/login" \
    -H 'Content-Type: application/json' \
    -d '{"email":"customer1@swiftship.test","password":"SwiftShip#2026"}')"
  token="$(echo "$login_resp" | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')"
  if [[ -n "$token" ]]; then
    pass "[$label] POST /api/auth/login (seeded DB user) -> JWT issued"
  else
    fail "[$label] POST /api/auth/login failed: $login_resp"
    return 1
  fi

  # 5. Authenticated /api/me
  local me_code
  me_code="$(curl -s -o /dev/null -w '%{http_code}' "$base_url/api/me" -H "Authorization: Bearer $token")"
  [[ "$me_code" == "200" ]] && pass "[$label] GET /api/me -> 200 OK" || fail "[$label] GET /api/me -> $me_code"

  # 6. Public tracking against seeded init.sql data
  if curl -fsS "$base_url/api/track/SWIFT-DEV-001" | grep -q "SWIFT-DEV-001"; then
    pass "[$label] GET /api/track/SWIFT-DEV-001 -> seeded shipment returned from DB"
  else
    fail "[$label] GET /api/track/SWIFT-DEV-001 failed"
  fi

  # 7. Create shipment -> persisted in MySQL -> readable via tracking
  local create_resp tracking_no
  create_resp="$(curl -sS -X POST "$base_url/api/shipments" \
    -H 'Content-Type: application/json' \
    -H "Authorization: Bearer $token" \
    -d '{"sender_name":"Integration Test","sender_phone":"01011112222","pickup_address":"Cairo Hub","receiver_name":"Jane Doe","receiver_phone":"01033334444","receiver_address":"Alexandria","package_description":"E2E Test Parcel","delivery_fee":45.5}')"
  tracking_no="$(echo "$create_resp" | sed -n 's/.*"tracking_number":"\([^"]*\)".*/\1/p')"
  if [[ -n "$tracking_no" ]]; then
    pass "[$label] POST /api/shipments -> created $tracking_no"
  else
    fail "[$label] POST /api/shipments failed: $create_resp"
    return 1
  fi

  if curl -fsS "$base_url/api/track/$tracking_no" | grep -q "$tracking_no"; then
    pass "[$label] GET /api/track/$tracking_no -> verified DB write/read"
  else
    fail "[$label] GET /api/track/$tracking_no failed"
  fi
}

# ── Approach 1: Manual Podman ─────────────────────────────────
if [[ "$RUN_MANUAL" == "true" ]]; then
  sect "Approach 1: Manual Podman Deployment (Without Compose)"
  cleanup_all

  podman network create swiftship-net >/dev/null
  podman volume create db_data >/dev/null
  podman volume create backend_logs >/dev/null

  info "Building images..."
  podman build -t swiftship-database:latest -f Database/Containerfile ./Database
  podman build --format docker -t swiftship-backend:latest -f Backend/Containerfile ./Backend
  podman build -t swiftship-frontend:latest -f Frontend/Containerfile ./Frontend

  info "Starting swiftship-db..."
  podman run -d \
    --name swiftship-db \
    --network swiftship-net \
    --network-alias database \
    --secret db_root_password,type=mount,target=/run/secrets/db_root_password \
    --secret db_password,type=mount,target=/run/secrets/db_password \
    -e MYSQL_ROOT_PASSWORD_FILE=/run/secrets/db_root_password \
    -e MYSQL_DATABASE=swiftship \
    -e MYSQL_USER=swiftship \
    -e MYSQL_PASSWORD_FILE=/run/secrets/db_password \
    -v db_data:/var/lib/mysql \
    swiftship-database:latest >/dev/null

  info "Waiting for MySQL readiness..."
  for _ in $(seq 1 40); do
    if podman exec swiftship-db sh -c 'MYSQL_PWD=$(cat /run/secrets/db_password) mysqladmin ping -h 127.0.0.1 -u swiftship --silent' >/dev/null 2>&1; then
      break
    fi
    sleep 3
  done

  info "Starting swiftship-backend..."
  podman run -d \
    --name swiftship-backend \
    --network swiftship-net \
    --network-alias backend \
    --secret db_password,type=mount,target=/run/secrets/db_password \
    --secret jwt_secret,type=mount,target=/run/secrets/jwt_secret \
    -e DB_HOST=database \
    -e DB_PORT=3306 \
    -e DB_NAME=swiftship \
    -e DB_USER=swiftship \
    -e DB_PASSWORD_FILE=/run/secrets/db_password \
    -e JWT_SECRET_FILE=/run/secrets/jwt_secret \
    -e GIN_MODE=release \
    -e CORS_ORIGINS="http://localhost:8080,http://localhost,http://localhost:80" \
    -v backend_logs:/app/logs \
    swiftship-backend:latest >/dev/null

  info "Starting swiftship-frontend..."
  podman run -d \
    --name swiftship-frontend \
    --network swiftship-net \
    -p 8080:8080 \
    -e PORT=8080 \
    -e BACKEND_URL=http://backend:8080 \
    swiftship-frontend:latest >/dev/null

  run_e2e_checks "Manual"
  cleanup_manual
fi

# ── Approach 2: Podman Compose ────────────────────────────────
if [[ "$RUN_COMPOSE" == "true" ]]; then
  sect "Approach 2: Podman Compose Deployment"
  cleanup_all

  if command -v podman-compose >/dev/null 2>&1; then
    COMPOSE_CMD=(podman-compose)
  else
    COMPOSE_CMD=(podman compose)
  fi

  info "Starting stack via ${COMPOSE_CMD[*]}..."
  "${COMPOSE_CMD[@]}" -f "$REPO_ROOT/compose.yaml" up -d --build

  run_e2e_checks "Compose"
  cleanup_compose
fi

sect "Integration Test Summary"
echo "Passed: $PASS_COUNT | Failed: $FAIL_COUNT"
[[ "$FAIL_COUNT" -eq 0 ]]
