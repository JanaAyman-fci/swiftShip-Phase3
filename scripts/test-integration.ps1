<#
.SYNOPSIS
    Full-Stack Integration Test Suite for SwiftShip (Member 4).
    Verifies both Approach 1 (Manual Podman) and Approach 2 (Podman Compose).
#>
param(
    [switch]$ManualOnly,
    [switch]$ComposeOnly
)

$ErrorActionPreference = "Stop"

if (Test-Path "$env:LOCALAPPDATA\Programs\Podman\podman.exe") {
    $env:PATH = "$env:LOCALAPPDATA\Programs\Podman;" + $env:PATH
}
Get-ChildItem -Path "$env:APPDATA\Python\Python*\Scripts" -Directory -ErrorAction SilentlyContinue | ForEach-Object {
    if ($env:PATH -notlike "*$($_.FullName)*") {
        $env:PATH = "$($_.FullName);" + $env:PATH
    }
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot  = Split-Path -Parent $scriptDir
Set-Location $repoRoot

$script:PassCount = 0
$script:FailCount = 0

function Pass([string]$Msg) { $script:PassCount++; Write-Host "  [PASS] $Msg" -ForegroundColor Green }
function Fail([string]$Msg) { $script:FailCount++; Write-Host "  [FAIL] $Msg" -ForegroundColor Red }
function Info([string]$Msg) { Write-Host "  [INFO] $Msg" -ForegroundColor Yellow }
function Sect([string]$Msg) { Write-Host "`n=== $Msg ===" -ForegroundColor Cyan }

function Invoke-Compose([string[]]$ComposeArgs) {
    if (Get-Command podman-compose -ErrorAction SilentlyContinue) {
        & podman-compose @ComposeArgs
    } else {
        & podman compose @ComposeArgs
    }
}

function Cleanup-All {
    Info "Cleaning up test containers..."
    $prev = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        if ((Get-Command podman-compose -ErrorAction SilentlyContinue) -or -not $ManualOnly) {
            Invoke-Compose @("-f", "$repoRoot\compose.yaml", "down", "-v") 2>$null | Out-Null
        }
        podman rm -f swiftship-frontend swiftship-backend swiftship-db 2>$null | Out-Null
        podman network rm swiftship-net 2>$null | Out-Null
    } finally {
        $ErrorActionPreference = $prev
    }
}

function Invoke-E2EChecks([string]$Label) {
    $baseUrl = "http://localhost:8080"
    Sect "Verifying Container Communication & Secrets ($Label)"

    # 1. Verify secrets mounted in backend & no plaintext password env
    podman exec swiftship-backend sh -c "test -s /run/secrets/db_password && test -s /run/secrets/jwt_secret" 2>$null
    if ($LASTEXITCODE -eq 0) {
        Pass "[$Label] Backend Podman secrets mounted at /run/secrets/"
    } else {
        Fail "[$Label] Backend Podman secrets missing"
    }

    $envJson = podman inspect swiftship-backend --format "{{json .Config.Env}}"
    if (($envJson -match "DB_PASSWORD_FILE=/run/secrets/db_password") -and ($envJson -notmatch '"DB_PASSWORD=')) {
        Pass "[$Label] Backend uses DB_PASSWORD_FILE (no plaintext DB_PASSWORD env)"
    } else {
        Fail "[$Label] Backend env var secret check failed"
    }

    # 2. Wait for /api/health via frontend nginx reverse proxy
    Info "Waiting for $baseUrl/api/health..."
    $ready = $false
    for ($i = 1; $i -le 30; $i++) {
        try {
            $health = Invoke-RestMethod -Uri "$baseUrl/api/health" -Method Get -TimeoutSec 3
            if ($health.message -eq "Delivery API is running") {
                $ready = $true
                break
            }
        } catch {}
        Start-Sleep -Seconds 2
    }
    if ($ready) {
        Pass "[$Label] Frontend -> Backend proxy (/api/health -> 200 OK)"
    } else {
        Fail "[$Label] /api/health did not become ready in time"
        return
    }

    # 3. Frontend SPA & fallback route
    foreach ($path in @("/", "/login")) {
        try {
            $resp = Invoke-WebRequest -Uri "$baseUrl$path" -UseBasicParsing -TimeoutSec 5
            if ($resp.StatusCode -eq 200) { Pass "[$Label] GET $path -> 200 OK" }
            else { Fail "[$Label] GET $path -> $($resp.StatusCode)" }
        } catch {
            Fail "[$Label] GET $path failed: $_"
        }
    }

    # 4. Seeded login (Frontend -> Backend -> MySQL)
    $loginBody = @{ email = "customer1@swiftship.test"; password = "SwiftShip#2026" } | ConvertTo-Json
    $token = ""
    try {
        $loginRes = Invoke-RestMethod -Uri "$baseUrl/api/auth/login" -Method Post -Body $loginBody -ContentType "application/json"
        $token = $loginRes.token
        if ($token) { Pass "[$Label] POST /api/auth/login (seeded DB user) -> JWT issued" }
        else { Fail "[$Label] POST /api/auth/login returned no token" }
    } catch {
        Fail "[$Label] POST /api/auth/login failed: $_"
        return
    }

    # 5. Authenticated /api/me
    try {
        $me = Invoke-RestMethod -Uri "$baseUrl/api/me" -Method Get -Headers @{ Authorization = "Bearer $token" }
        Pass "[$Label] GET /api/me -> 200 OK (user: $($me.name), role: $($me.role))"
    } catch {
        Fail "[$Label] GET /api/me failed: $_"
    }

    # 6. Public tracking against seeded init.sql data
    try {
        $trackSeed = Invoke-RestMethod -Uri "$baseUrl/api/track/SWIFT-DEV-001" -Method Get
        if ($trackSeed.shipment.tracking_number -eq "SWIFT-DEV-001") {
            Pass "[$Label] GET /api/track/SWIFT-DEV-001 -> seeded shipment returned from DB"
        } else {
            Fail "[$Label] Unexpected tracking payload"
        }
    } catch {
        Fail "[$Label] GET /api/track/SWIFT-DEV-001 failed: $_"
    }

    # 7. Create shipment -> persisted in MySQL -> readable via tracking
    $shipBody = @{
        sender_name         = "Integration Test"
        sender_phone        = "01011112222"
        pickup_address      = "Cairo Hub"
        receiver_name       = "Jane Doe"
        receiver_phone      = "01033334444"
        receiver_address    = "Alexandria"
        package_description = "E2E Test Parcel"
        delivery_fee        = 45.5
    } | ConvertTo-Json

    try {
        $created = Invoke-RestMethod -Uri "$baseUrl/api/shipments" -Method Post -Body $shipBody -ContentType "application/json" -Headers @{ Authorization = "Bearer $token" }
        $trackingNo = $created.tracking_number
        if ($trackingNo) {
            Pass "[$Label] POST /api/shipments -> created $trackingNo"
            $fetched = Invoke-RestMethod -Uri "$baseUrl/api/track/$trackingNo" -Method Get
            if ($fetched.shipment.tracking_number -eq $trackingNo) {
                Pass "[$Label] GET /api/track/$trackingNo -> verified DB write/read"
            } else {
                Fail "[$Label] Tracking check mismatch for $trackingNo"
            }
        } else {
            Fail "[$Label] POST /api/shipments returned no tracking_number"
        }
    } catch {
        Fail "[$Label] POST /api/shipments failed: $_"
    }
}

try {
    Sect "Preflight Checks"
    if (-not (Get-Command podman -ErrorAction SilentlyContinue)) {
        throw "podman CLI not found in PATH."
    }
    $null = podman info 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Cannot connect to Podman daemon/machine. Run 'podman machine init; podman machine start' (requires WSL2 or Hyper-V) and retry."
    }
    Pass "Podman is reachable ($(podman --version))"

    & "$scriptDir\setup-secrets.ps1"

    $runManual  = -not $ComposeOnly
    $runCompose = -not $ManualOnly

    if ($runManual) {
        Sect "Approach 1: Manual Podman Deployment (Without Compose)"
        Cleanup-All

        podman network create swiftship-net | Out-Null
        podman volume create db_data | Out-Null
        podman volume create backend_logs | Out-Null

        Info "Building images..."
        podman build -t swiftship-database:latest -f Database/Containerfile ./Database
        podman build --format docker -t swiftship-backend:latest -f Backend/Containerfile ./Backend
        podman build -t swiftship-frontend:latest -f Frontend/Containerfile ./Frontend

        Info "Starting swiftship-db..."
        podman run -d `
            --name swiftship-db `
            --network swiftship-net `
            --network-alias database `
            --secret "db_root_password,type=mount,target=/run/secrets/db_root_password" `
            --secret "db_password,type=mount,target=/run/secrets/db_password" `
            -e "MYSQL_ROOT_PASSWORD_FILE=/run/secrets/db_root_password" `
            -e "MYSQL_DATABASE=swiftship" `
            -e "MYSQL_USER=swiftship" `
            -e "MYSQL_PASSWORD_FILE=/run/secrets/db_password" `
            -v "db_data:/var/lib/mysql" `
            swiftship-database:latest | Out-Null

        Info "Waiting for MySQL readiness..."
        $dbReady = $false
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        for ($i = 1; $i -le 40; $i++) {
            podman exec swiftship-db sh -c 'MYSQL_PWD=$(cat /run/secrets/db_password) mysqladmin ping -h 127.0.0.1 -u swiftship --silent' 2>$null
            if ($LASTEXITCODE -eq 0) { $dbReady = $true; break }
            Start-Sleep -Seconds 3
        }
        $ErrorActionPreference = $prevEap
        if (-not $dbReady) { throw "MySQL did not become ready in time." }

        Info "Starting swiftship-backend..."
        podman run -d `
            --name swiftship-backend `
            --network swiftship-net `
            --network-alias backend `
            --secret "db_password,type=mount,target=/run/secrets/db_password" `
            --secret "jwt_secret,type=mount,target=/run/secrets/jwt_secret" `
            -e "DB_HOST=database" `
            -e "DB_PORT=3306" `
            -e "DB_NAME=swiftship" `
            -e "DB_USER=swiftship" `
            -e "DB_PASSWORD_FILE=/run/secrets/db_password" `
            -e "JWT_SECRET_FILE=/run/secrets/jwt_secret" `
            -e "GIN_MODE=release" `
            -e "CORS_ORIGINS=http://localhost:8080,http://localhost,http://localhost:80" `
            -v "backend_logs:/app/logs" `
            swiftship-backend:latest | Out-Null

        Info "Starting swiftship-frontend..."
        podman run -d `
            --name swiftship-frontend `
            --network swiftship-net `
            -p "8080:8080" `
            -e "PORT=8080" `
            -e "BACKEND_URL=http://backend:8080" `
            swiftship-frontend:latest | Out-Null

        Invoke-E2EChecks "Manual"
        Cleanup-All
    }

    if ($runCompose) {
        Sect "Approach 2: Podman Compose Deployment"
        Cleanup-All

        Info "Starting stack via Compose..."
        Invoke-Compose @("-f", "$repoRoot\compose.yaml", "up", "-d", "--build")
        if ($LASTEXITCODE -ne 0) { throw "Compose startup failed." }

        Invoke-E2EChecks "Compose"
        Cleanup-All
    }

    Sect "Integration Test Summary"
    Write-Host "Passed: $script:PassCount | Failed: $script:FailCount"
    if ($script:FailCount -gt 0) { exit 1 }
} finally {
    Cleanup-All
}
