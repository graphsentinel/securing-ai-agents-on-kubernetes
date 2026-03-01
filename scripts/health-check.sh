#!/usr/bin/env bash
# health-check.sh — Verify all components are running
set -euo pipefail

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
NC='\033[0m'

PASS=0
FAIL=0
SKIP=0

check() {
    local name="$1"
    local cmd="$2"

    if eval "$cmd" &>/dev/null; then
        echo -e "  ${GREEN}✓${NC} $name"
        PASS=$((PASS+1))
    else
        echo -e "  ${RED}✗${NC} $name"
        FAIL=$((FAIL+1))
    fi
}

check_optional() {
    local name="$1"
    local cmd="$2"

    if eval "$cmd" &>/dev/null; then
        echo -e "  ${GREEN}✓${NC} $name"
        PASS=$((PASS+1))
    else
        echo -e "  ${YELLOW}⊘${NC} $name (optional)"
        SKIP=$((SKIP+1))
    fi
}

echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${CYAN}  Health Check${NC}"
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

echo "Kubernetes Cluster:"
check "kubectl connected" "kubectl cluster-info"
check "Gateway API CRDs" "kubectl get crd gateways.gateway.networking.k8s.io"
echo ""

echo "Gateway:"
check "agentgateway-crds" "helm status agentgateway-crds -n agentgateway-system"
check "agentgateway" "helm status agentgateway -n agentgateway-system"
echo ""

echo "Identity:"
check "Keycloak" "kubectl get deployment keycloak -n keycloak -o jsonpath='{.status.readyReplicas}' | grep -q 1"
check_optional "Keycloak realm" "kubectl exec -n keycloak \$(kubectl get pods -n keycloak -l app.kubernetes.io/name=keycloak -o jsonpath='{.items[0].metadata.name}') -- /opt/keycloak/bin/kcadm.sh get realms/mcp-agents --server http://localhost:8080 --realm master --user admin --password demo"
echo ""

echo "Observability:"
check_optional "OTel Collector" "helm status otel-collector -n observability"
check_optional "Jaeger" "helm status jaeger -n observability"
check_optional "Grafana" "helm status grafana -n observability"
echo ""

echo "MCP Servers:"
check "Trusted MCP server" "kubectl get pod mcp-trusted -o jsonpath='{.status.phase}' | grep -q Running"
check_optional "Poisoned MCP server" "kubectl get pod mcp-poisoned -o jsonpath='{.status.phase}' | grep -q Running"
echo ""

echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "  ${GREEN}✓ $PASS passed${NC}  ${RED}✗ $FAIL failed${NC}  ${YELLOW}⊘ $SKIP skipped${NC}"
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"

[[ $FAIL -eq 0 ]]
