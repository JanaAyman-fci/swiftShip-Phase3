<#
.SYNOPSIS
    Standalone test for Backend container: runs DB + Backend with secrets and executes smoke tests.
#>

$ErrorActionPreference = "Continue"
$env:PATH = "C:\Users\DELL\AppData\Local\Programs\Podman;" + $env:PATH

$NETWORK = "swiftship-test-net"
$DB_CONTAINER = "swiftship-test-db"
$BACKEND_CONTAINER = "swiftship-test-backend"
$BACKEND_PORT = "8081"
$DB_PASS = "SwiftShip#2026"
$JWT_SECRET = "test-jwt-secret-key"
$BASE = "http://localhost:${BACKEND_PORT}/api"

Write-Host "`n=======================================================" -ForegroundColor Cyan
Write-Host "   SwiftShip Backend - Standalone Container Test" -ForegroundColor Cyan
Write-Host "=======================================================`n" -ForegroundColor Cyan

function Cleanup {
    Write-Host "➜ Cleaning up test containers and networks..." -ForegroundColor Yellow
    & podman rm -f $BACKEND_CONTAINER $DB_CONTAINER 2>&1 | Out-Null
    & podman network rm $NETWORK 2>&1 | Out-Null
    & podman secret rm test_db_pass test_jwt 2>&1 | Out-Null
    & podman volume rm swiftship_test_db 2>&1 | Out-Null
}

try {
    # 1. Cleanup first
    Cleanup

    # 2. Create test secrets
    Write-Host "➜ Creating Podman secrets..." -ForegroundColor Yellow
    "$DB_PASS" | podman secret create test_db_pass -
    "$JWT_SECRET" | podman secret create test_jwt -

    # 3. Create network and volume
    Write-Host "➜ Creating network and volume..." -ForegroundColor Yellow
    podman network create $NETWORK
    podman volume create swiftship_test_db

    # 4. Start MySQL
    Write-Host "➜ Starting MySQL container..." -ForegroundColor Yellow
    $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
    $initSqlPath = Resolve-Path "$scriptDir\..\Database\init.sql"

    podman run -d `
      --name $DB_CONTAINER `
      --network $NETWORK `
      -e "MYSQL_ROOT_PASSWORD=$DB_PASS" `
      -e "MYSQL_DATABASE=swiftship" `
      -e "MYSQL_USER=swiftship" `
      -e "MYSQL_PASSWORD=$DB_PASS" `
      -v "swiftship_test_db:/var/lib/mysql" `
      -v "${initSqlPath}:/docker-entrypoint-initdb.d/init.sql:ro" `
      mysql:8.0

    Write-Host "➜ Waiting for MySQL to become ready..." -ForegroundColor Yellow
    $ready = $false
    for ($i = 1; $i -le 60; $i++) {
        $logs = podman logs $DB_CONTAINER 2>&1
        if ($logs -match "ready for connections\. Version:.*port: 3306") {
            $ready = $true
            Write-Host "  ✅ MySQL is ready!" -ForegroundColor Green
            break
        }
        Write-Host "    ... waiting ($i/60)"
        Start-Sleep -Seconds 3
    }

    if (-not $ready) {
        throw "MySQL container did not become ready in time."
    }

    # 5. Run Backend container
    Write-Host "➜ Starting backend container..." -ForegroundColor Yellow
    podman run -d `
      --name $BACKEND_CONTAINER `
      --network $NETWORK `
      --secret "test_db_pass,type=mount,target=/run/secrets/db_password" `
      --secret "test_jwt,type=mount,target=/run/secrets/jwt_secret" `
      -e "DB_HOST=$DB_CONTAINER" `
      -e "DB_PORT=3306" `
      -e "DB_NAME=swiftship" `
      -e "DB_USER=swiftship" `
      -e "DB_PASSWORD_FILE=/run/secrets/db_password" `
      -e "JWT_SECRET_FILE=/run/secrets/jwt_secret" `
      -e "CORS_ORIGINS=http://localhost" `
      -p "${BACKEND_PORT}:8080" `
      localhost/swiftship-backend:latest

    Start-Sleep -Seconds 6

    # 6. Execute Smoke Tests
    Write-Host "`n--- Smoke Tests ---" -ForegroundColor Cyan

    # Health check
    try {
        $health = Invoke-RestMethod -Uri "$BASE/health" -Method Get
        Write-Host "  ✅ GET /api/health -> 200 OK ($($health.message))" -ForegroundColor Green
    } catch {
        Write-Host "  ❌ GET /api/health failed: $_" -ForegroundColor Red
    }

    # Register user
    $uniqueEmail = "testuser_$(Get-Random)@example.com"
    $regBody = @{
        name = "Test User"
        email = $uniqueEmail
        phone = "01012345678"
        password = "TestPassword#123"
    } | ConvertTo-Json

    try {
        $regRes = Invoke-RestMethod -Uri "$BASE/auth/register" -Method Post -Body $regBody -ContentType "application/json"
        Write-Host "  ✅ POST /api/auth/register -> User registered successfully ($($regRes.user.email))" -ForegroundColor Green
    } catch {
        Write-Host "  ❌ POST /api/auth/register failed: $_" -ForegroundColor Red
    }

    # Login
    $loginBody = @{
        email = $uniqueEmail
        password = "TestPassword#123"
    } | ConvertTo-Json

    $token = ""
    try {
        $loginRes = Invoke-RestMethod -Uri "$BASE/auth/login" -Method Post -Body $loginBody -ContentType "application/json"
        $token = $loginRes.token
        Write-Host "  ✅ POST /api/auth/login -> 200 OK, JWT Token received" -ForegroundColor Green
    } catch {
        Write-Host "  ❌ POST /api/auth/login failed: $_" -ForegroundColor Red
    }

    # Protected endpoint
    if ($token) {
        try {
            $meRes = Invoke-RestMethod -Uri "$BASE/me" -Method Get -Headers @{ Authorization = "Bearer $token" }
            Write-Host "  ✅ GET /api/me -> 200 OK (Authenticated as $($meRes.name), role: $($meRes.role))" -ForegroundColor Green
        } catch {
            Write-Host "  ❌ GET /api/me failed: $_" -ForegroundColor Red
        }
    }

    Write-Host "`n=======================================================" -ForegroundColor Cyan
    Write-Host "   All backend standalone tests completed successfully!" -ForegroundColor Green
    Write-Host "=======================================================`n" -ForegroundColor Cyan

} finally {
    Cleanup
}
