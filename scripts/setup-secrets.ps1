<#
.SYNOPSIS
    Generates secret files in ./secrets/ (for Compose) and creates Podman Secrets (for manual deployment).
#>
param(
    [string]$DbRootPassword = $env:DB_ROOT_PASSWORD,
    [string]$DbPassword     = $env:DB_PASSWORD,
    [string]$JwtSecret      = $env:JWT_SECRET,
    [switch]$Force,
    [switch]$FilesOnly
)

$ErrorActionPreference = "Stop"

function New-RandomSecret([int]$ByteLength = 24) {
    $bytes = New-Object byte[] $ByteLength
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    return [Convert]::ToBase64String($bytes) -replace '[+/=]', ''
}

$repoRoot   = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$secretsDir = Join-Path $repoRoot "secrets"

if (-not (Test-Path $secretsDir)) {
    New-Item -ItemType Directory -Path $secretsDir | Out-Null
}

if (-not $DbRootPassword) { $DbRootPassword = New-RandomSecret 24 }
if (-not $DbPassword)     { $DbPassword     = New-RandomSecret 24 }
if (-not $JwtSecret)      { $JwtSecret      = New-RandomSecret 36 }

$secretMap = [ordered]@{
    "db_root_password" = $DbRootPassword
    "db_password"      = $DbPassword
    "jwt_secret"       = $JwtSecret
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

foreach ($entry in $secretMap.GetEnumerator()) {
    $filePath = Join-Path $secretsDir "$($entry.Key).txt"
    if ((Test-Path $filePath) -and -not $Force) {
        Write-Host "[SKIP] $filePath already exists (pass -Force to overwrite)." -ForegroundColor Yellow
    } else {
        # Write without BOM and without trailing newline
        [System.IO.File]::WriteAllText($filePath, $entry.Value, $utf8NoBom)
        Write-Host "[OK]   Wrote $filePath" -ForegroundColor Green
    }
}

if ($FilesOnly) {
    exit 0
}

# Register secrets in Podman if Podman daemon/machine is reachable
$podmanExe = Get-Command podman -ErrorAction SilentlyContinue
if (-not $podmanExe -and (Test-Path "$env:LOCALAPPDATA\Programs\Podman\podman.exe")) {
    $env:PATH = "$env:LOCALAPPDATA\Programs\Podman;" + $env:PATH
    $podmanExe = Get-Command podman -ErrorAction SilentlyContinue
}

if (-not $podmanExe) {
    Write-Warning "Podman CLI not found in PATH; skipped 'podman secret create'."
    exit 0
}

$null = podman info 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Warning "Podman machine/socket is not running; skipped 'podman secret create'. Start Podman and re-run."
    exit 0
}

foreach ($entry in $secretMap.GetEnumerator()) {
    $filePath = Join-Path $secretsDir "$($entry.Key).txt"
    $exists = podman secret ls --format "{{.Name}}" | Where-Object { $_ -eq $entry.Key }
    if ($exists) {
        if ($Force) {
            podman secret rm $entry.Key | Out-Null
            podman secret create $entry.Key $filePath | Out-Null
            Write-Host "[OK]   Recreated Podman secret '$($entry.Key)'" -ForegroundColor Green
        } else {
            Write-Host "[SKIP] Podman secret '$($entry.Key)' already exists (pass -Force to recreate)." -ForegroundColor Yellow
        }
    } else {
        podman secret create $entry.Key $filePath | Out-Null
        Write-Host "[OK]   Created Podman secret '$($entry.Key)'" -ForegroundColor Green
    }
}
