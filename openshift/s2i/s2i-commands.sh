#!/usr/bin/env bash
# =============================================================================
# SwiftShip Golang Backend - OpenShift Source-to-Image (S2I) & OC CLI Commands
# =============================================================================
set -euo pipefail

# 1. Set your OpenShift project/namespace and GitHub repository URL
NAMESPACE="${OPENSHIFT_PROJECT:-$(oc project -q)}"
REPO_URL="${REPO_URL:-https://github.com/JanaAyman-fci/swiftShip-Phase3.git}"
BRANCH="${BRANCH:-main}"

echo "Using OpenShift project: ${NAMESPACE}"
echo "Using Git repository:    ${REPO_URL} (${BRANCH})"

# 2. Apply ConfigMap and Secret (Database connection + JWT settings)
oc apply -f ../backend-configmap.yaml
oc apply -f ../backend-secret.yaml

# 3. Create ImageStream & S2I BuildConfig, then start the S2I build
oc apply -f backend-imagestream.yaml
oc apply -f backend-buildconfig.yaml
oc start-build swiftship-backend-s2i --follow --wait

# Alternative (pure OC CLI without BuildConfig YAML):
# oc new-build openshift/golang:latest~"${REPO_URL}#${BRANCH}" \
#   --context-dir=Backend \
#   --name=swiftship-backend

# 4. Deploy the S2I-built image using Deployment, Service, and Route
sed "s|<NAMESPACE>|${NAMESPACE}|g" ../backend-deployment.yaml | oc apply -f -
oc apply -f ../backend-service.yaml
oc apply -f ../backend-route.yaml

# 5. Wait for rollout and print the public Route URL
oc rollout status deployment/swiftship-backend --timeout=180s
ROUTE_HOST=$(oc get route swiftship-backend -o jsonpath='{.spec.host}')
echo "Backend Route URL: https://${ROUTE_HOST}"

# 6. Verify health and MySQL database connectivity
echo "Testing /api/health..."
curl -fsS "https://${ROUTE_HOST}/api/health" && echo ""
echo "Testing /api/ready (MySQL DB ping)..."
curl -fsS "https://${ROUTE_HOST}/api/ready" && echo ""
