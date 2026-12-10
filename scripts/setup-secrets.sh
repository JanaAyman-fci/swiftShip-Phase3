#!/usr/bin/env bash
# =============================================================
# Generates secret files in ./secrets/ (for Compose) and creates
# Podman Secrets (for manual podman run deployment).
# Usage:
#   ./scripts/setup-secrets.sh [--force] [--files-only]
# =============================================================
set -euo pipefail

FORCE=false
FILES_ONLY=false
for arg in "$@"; do
  case "$arg" in
    --force)      FORCE=true ;;
    --files-only) FILES_ONLY=true ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SECRETS_DIR="$REPO_ROOT/secrets"

mkdir -p "$SECRETS_DIR"
chmod 700 "$SECRETS_DIR"

gen_secret() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 24
  else
    LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 32
  fi
}

DB_ROOT_PASSWORD="${DB_ROOT_PASSWORD:-$(gen_secret)}"
DB_PASSWORD="${DB_PASSWORD:-$(gen_secret)}"
JWT_SECRET="${JWT_SECRET:-$(gen_secret)}"

write_secret_file() {
  local name="$1"
  local value="$2"
  local path="$SECRETS_DIR/${name}.txt"
  if [[ -f "$path" && "$FORCE" != "true" ]]; then
    echo "[SKIP] $path already exists (pass --force to overwrite)."
  else
    printf '%s' "$value" > "$path"
    chmod 600 "$path"
    echo "[OK]   Wrote $path"
  fi
}

write_secret_file "db_root_password" "$DB_ROOT_PASSWORD"
write_secret_file "db_password"      "$DB_PASSWORD"
write_secret_file "jwt_secret"       "$JWT_SECRET"

if [[ "$FILES_ONLY" == "true" ]]; then
  exit 0
fi

if ! command -v podman >/dev/null 2>&1; then
  echo "[WARN] podman CLI not found; skipped 'podman secret create'." >&2
  exit 0
fi

if ! podman info >/dev/null 2>&1; then
  echo "[WARN] Podman daemon/machine is not reachable; skipped 'podman secret create'." >&2
  exit 0
fi

register_podman_secret() {
  local name="$1"
  local path="$SECRETS_DIR/${name}.txt"
  if podman secret ls --format '{{.Name}}' | grep -qx "$name"; then
    if [[ "$FORCE" == "true" ]]; then
      podman secret rm "$name" >/dev/null
      podman secret create "$name" "$path" >/dev/null
      echo "[OK]   Recreated Podman secret '$name'"
    else
      echo "[SKIP] Podman secret '$name' already exists (pass --force to recreate)."
    fi
  else
    podman secret create "$name" "$path" >/dev/null
    echo "[OK]   Created Podman secret '$name'"
  fi
}

register_podman_secret "db_root_password"
register_podman_secret "db_password"
register_podman_secret "jwt_secret"
