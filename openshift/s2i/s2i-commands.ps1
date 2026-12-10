# =============================================================================
# SwiftShip Golang Backend - OpenShift Source-to-Image (S2I) PowerShell Script
# =============================================================================
$ErrorActionPreference = "Stop"

# 1. Resolve current OpenShift project/namespace
$NAMESPACE = (oc project -q).Trim()
$REPO_URL = if ($env:REPO_URL) { $env:REPO_URL } else { "https://github.com/JanaAyman-fci/swiftShip-Phase3.git" }

Write-Host "Using OpenShift project: $NAMESPACE"
Write-Host "Using Git repository:    $REPO_URL"

# 2. Apply ConfigMap and Secret (Database connection + JWT settings)
oc apply -f "$PSScriptRoot\..\backend-configmap.yaml"
oc apply -f "$PSScriptRoot\..\backend-secret.yaml"

# 3. Create ImageStream & S2I BuildConfig, then start the S2I build
oc apply -f "$PSScriptRoot\backend-imagestream.yaml"
oc apply -f "$PSScriptRoot\backend-buildconfig.yaml"
oc start-build swiftship-backend-s2i --follow --wait

# 4. Deploy the S2I-built image using Deployment, Service, and Route
(Get-Content "$PSScriptRoot\..\backend-deployment.yaml") -replace "<NAMESPACE>", $NAMESPACE | oc apply -f -
oc apply -f "$PSScriptRoot\..\backend-service.yaml"
oc apply -f "$PSScriptRoot\..\backend-route.yaml"

# 5. Wait for rollout and print the public Route URL
oc rollout status deployment/swiftship-backend --timeout=180s
$ROUTE_HOST = (oc get route swiftship-backend -o jsonpath='{.spec.host}').Trim()
Write-Host "Backend Route URL: https://$ROUTE_HOST"

# 6. Verify health and MySQL database connectivity
Write-Host "Testing /api/health..."
Invoke-RestMethod -Uri "https://$ROUTE_HOST/api/health"
Write-Host "Testing /api/ready (MySQL DB ping)..."
Invoke-RestMethod -Uri "https://$ROUTE_HOST/api/ready"
