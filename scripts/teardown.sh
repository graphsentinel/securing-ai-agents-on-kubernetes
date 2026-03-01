#!/usr/bin/env bash
# teardown.sh — Clean up all deployed components
# Removes Helm releases, namespaces, and optionally the k3d cluster.
set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[0;33m'
CYAN='\033[0;36m'
NC='\033[0m'

info()  { echo -e "${CYAN}▸ $*${NC}"; }
ok()    { echo -e "${GREEN}  ✓ $*${NC}"; }
skip()  { echo -e "${YELLOW}  ⊘ $* (not found, skipping)${NC}"; }

echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${CYAN}  Securing AI Agents on Kubernetes — Teardown${NC}"
echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo ""

# Stop port-forwards
info "Stopping port-forwards..."
pkill -f "kubectl port-forward" 2>/dev/null && ok "Port-forwards stopped" || skip "Port-forwards"

# Remove MCP servers
info "Removing MCP servers..."
kubectl delete pod mcp-trusted mcp-poisoned --ignore-not-found 2>/dev/null && ok "MCP servers removed" || skip "MCP servers"
kubectl delete svc mcp-trusted mcp-poisoned --ignore-not-found 2>/dev/null || true

# Keycloak (manifest-based, not Helm)
if kubectl get deployment keycloak -n keycloak &>/dev/null; then
    info "Removing Keycloak..."
    kubectl delete -f "$(dirname "$(dirname "${BASH_SOURCE[0]}")")/deploy/manifests/keycloak.yaml" --ignore-not-found 2>/dev/null || \
        kubectl delete deployment keycloak -n keycloak --ignore-not-found
    ok "Keycloak removed"
else
    skip "Keycloak"
fi

# Helm releases
for release_ns in "grafana:observability" "jaeger:observability" "otel-collector:observability" "agentgateway:agentgateway-system" "agentgateway-crds:agentgateway-system"; do
    release="${release_ns%%:*}"
    ns="${release_ns##*:}"
    if helm status "$release" -n "$ns" &>/dev/null; then
        info "Removing Helm release: $release..."
        helm uninstall "$release" -n "$ns"
        ok "$release removed"
    else
        skip "Helm release $release"
    fi
done

# Namespaces
for ns in observability keycloak agentgateway-system; do
    if kubectl get namespace "$ns" &>/dev/null; then
        info "Removing namespace: $ns..."
        kubectl delete namespace "$ns" --timeout=60s
        ok "Namespace $ns removed"
    else
        skip "Namespace $ns"
    fi
done

# Gateway API CRDs (optional)
if kubectl get crd gateways.gateway.networking.k8s.io &>/dev/null; then
    info "Removing Gateway API CRDs..."
    kubectl delete -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.4.0/standard-install.yaml 2>/dev/null
    ok "Gateway API CRDs removed"
fi

# k3d cluster
if command -v k3d &>/dev/null; then
    if k3d cluster list 2>/dev/null | grep -q mcp-zero-trust; then
        echo ""
        read -p "Delete k3d cluster 'mcp-zero-trust'? [y/N] " -n 1 -r
        echo ""
        if [[ $REPLY =~ ^[Yy]$ ]]; then
            k3d cluster delete mcp-zero-trust
            ok "k3d cluster deleted"
            # Also remove registry
            k3d registry delete mcp-registry 2>/dev/null && ok "k3d registry deleted" || true
        else
            skip "k3d cluster (kept)"
        fi
    fi
fi

echo ""
echo -e "${GREEN}━━━ Teardown complete ━━━${NC}"
