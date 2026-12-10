# Secrets Configuration Templates

The `secrets/` directory is excluded from Git via `.gitignore` so real credentials are never committed.

## Option A — Automated Setup (Recommended)

Run the helper script from the `swiftShip-Phase2/` root to generate secret files in `./secrets/` (used by `compose.yaml`) and register them in Podman's secret store (used by manual `podman run`):

**PowerShell (Windows):**
```powershell
.\scripts\setup-secrets.ps1
```

**Bash (Linux / macOS / WSL):**
```bash
chmod +x scripts/setup-secrets.sh
./scripts/setup-secrets.sh
```

## Option B — Manual Setup

Create the `secrets/` directory and write each secret **without a trailing newline**:

```bash
mkdir -p secrets
printf '%s' 'REPLACE_WITH_STRONG_ROOT_PASSWORD' > secrets/db_root_password.txt
printf '%s' 'REPLACE_WITH_STRONG_DB_PASSWORD'   > secrets/db_password.txt
printf '%s' 'REPLACE_WITH_LONG_RANDOM_JWT_KEY'  > secrets/jwt_secret.txt
chmod 600 secrets/*.txt
```

Then register them with Podman for Approach 1 (Manual Deployment):

```bash
podman secret create db_root_password secrets/db_root_password.txt
podman secret create db_password      secrets/db_password.txt
podman secret create jwt_secret       secrets/jwt_secret.txt
podman secret ls
```
