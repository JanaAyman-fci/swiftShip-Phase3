#!/usr/bin/env bash
# =============================================================
# test-backend.sh
# Standalone test: build and run ONLY the backend container,
# wired to a temporary MySQL container, then smoke-test all
# key API endpoints.
#
# Usage:
#   chmod +x test-backend.sh
#   ./test-backend.sh
#
# Requirements: podman, curl
# =============================================================

set -euo pipefail

# ── Config ────────────────────────────────────────────────────
NETWORK="swiftship-test-net"
DB_CONTAINER="swiftship-test-db"
BACKEND_CONTAINER="swiftship-test-backend"
BACKEND_PORT="8081"           # use 8081 to avoid conflict with any running app
DB_PASS="SwiftShip#2026"
JWT_SECRET="test-jwt-secret-key"
BASE="http://localhost:${BACKEND_PORT}/api"

# ── Colours ───────────────────────────────────────────────────
GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; NC='\033[0m'
pass() { echo -e "${GREEN}  ✅ PASS${NC} – $*"; }
fail() { echo -e "${RED}  ❌ FAIL${NC} – $*"; }
info() { echo -e "${YELLOW}  ➜${NC} $*"; }

# ── Cleanup on exit ───────────────────────────────────────────
cleanup() {
  info "Cleaning up test containers…"
  podman rm -f "$BACKEND_CONTAINER" "$DB_CONTAINER" 2>/dev/null || true
  podman network rm "$NETWORK" 2>/dev/null || true
  podman secret rm test_db_pass test_jwt 2>/dev/null || true
  podman volume rm swiftship_test_db 2>/dev/null || true
}
trap cleanup EXIT

echo ""
echo "======================================================="
echo "   SwiftShip Backend – Standalone Container Test"
echo "======================================================="

# ── 1. Create test secrets ────────────────────────────────────
info "Creating Podman secrets…"
echo "$DB_PASS"    | podman secret create test_db_pass - 2>/dev/null || true
echo "$JWT_SECRET" | podman secret create test_jwt     - 2>/dev/null || true

# ── 2. Network & Volume ───────────────────────────────────────
info "Creating network and volume…"
podman network create "$NETWORK" 2>/dev/null || true
podman volume  create swiftship_test_db 2>/dev/null || true

# ── 3. Build backend image ────────────────────────────────────
info "Building backend image…"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
podman build -t swiftship-backend:test "$SCRIPT_DIR"
pass "Backend image built."

# ── 4. Start MySQL ────────────────────────────────────────────
info "Starting MySQL container…"
podman run -d \
  --name "$DB_CONTAINER" \
  --network "$NETWORK" \
  -e MYSQL_ROOT_PASSWORD="$DB_PASS" \
  -e MYSQL_DATABASE=swiftship \
  -e MYSQL_USER=swiftship \
  -e MYSQL_PASSWORD="$DB_PASS" \
  -v swiftship_test_db:/var/lib/mysql \
  -v "$SCRIPT_DIR/../Database/init.sql:/docker-entrypoint-initdb.d/init.sql:ro" \
  mysql:8.0

# Wait for MySQL to be ready
info "Waiting for MySQL to be ready…"
for i in $(seq 1 20); do
  if podman exec "$DB_CONTAINER" mysqladmin ping -h localhost -uswiftship -p"$DB_PASS" --silent 2>/dev/null; then
    pass "MySQL is ready."
    break
  fi
  echo "    … attempt $i/20"
  sleep 3
done

# ── 5. Start Backend ──────────────────────────────────────────
info "Starting backend container…"
podman run -d \
  --name "$BACKEND_CONTAINER" \
  --network "$NETWORK" \
  --secret test_db_pass,type=mount,target=/run/secrets/db_password \
  --secret test_jwt,type=mount,target=/run/secrets/jwt_secret \
  -e DB_HOST="$DB_CONTAINER" \
  -e DB_PORT=3306 \
  -e DB_NAME=swiftship \
  -e DB_USER=swiftship \
  -e DB_PASSWORD_FILE=/run/secrets/db_password \
  -e JWT_SECRET_FILE=/run/secrets/jwt_secret \
  -e CORS_ORIGINS="http://localhost" \
  -p "${BACKEND_PORT}:8080" \
  swiftship-backend:test

# Give it time to connect
sleep 5

# ── 6. Smoke Tests ────────────────────────────────────────────
echo ""
echo "--- Smoke Tests ---"

# Health check
STATUS=$(curl -s -o /dev/null -w "%{http_code}" "$BASE/health")
[ "$STATUS" = "200" ] && pass "GET /api/health → 200" || fail "GET /api/health → $STATUS"

# Register a new user
REG=$(curl -s -w "\n%{http_code}" -X POST "$BASE/auth/register" \
  -H "Content-Type: application/json" \
  -d '{"name":"Test User","email":"test@example.com","phone":"01012345678","password":"Test@1234"}')
REG_CODE=$(echo "$REG" | tail -1)
[ "$REG_CODE" = "201" ] && pass "POST /api/auth/register → 201" || fail "POST /api/auth/register → $REG_CODE"

# Login
LOGIN=$(curl -s -X POST "$BASE/auth/login" \
  -H "Content-Type: application/json" \
  -d '{"email":"test@example.com","password":"Test@1234"}')
TOKEN=$(echo "$LOGIN" | grep -o '"token":"[^"]*"' | cut -d'"' -f4)
[ -n "$TOKEN" ] && pass "POST /api/auth/login → token received" || fail "POST /api/auth/login → no token"

# Protected route
ME=$(curl -s -o /dev/null -w "%{http_code}" "$BASE/me" \
  -H "Authorization: Bearer $TOKEN")
[ "$ME" = "200" ] && pass "GET /api/me → 200 (auth works)" || fail "GET /api/me → $ME"

# Duplicate registration (should return 409)
DUP=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/register" \
  -H "Content-Type: application/json" \
  -d '{"name":"Test User","email":"test@example.com","phone":"01012345678","password":"Test@1234"}')
[ "$DUP" = "409" ] && pass "Duplicate register → 409 Conflict" || fail "Duplicate register → $DUP (expected 409)"

# Invalid login (wrong password)
BAD=$(curl -s -o /dev/null -w "%{http_code}" -X POST "$BASE/auth/login" \
  -H "Content-Type: application/json" \
  -d '{"email":"test@example.com","password":"WrongPass!"}')
[ "$BAD" = "401" ] && pass "Wrong password → 401 Unauthorized" || fail "Wrong password → $BAD (expected 401)"

# Unauthenticated protected route
UNAUTH=$(curl -s -o /dev/null -w "%{http_code}" "$BASE/me")
[ "$UNAUTH" = "401" ] && pass "No token → 401 Unauthorized" || fail "No token → $UNAUTH (expected 401)"

echo ""
echo "======================================================="
echo "   Test run complete."
echo "======================================================="
echo ""
