#!/usr/bin/env bash
# setup.sh — Idempotent deployment script
# Checks for existing components and only installs what's missing.
#
# Usage:
#   ./setup.sh all            # Deploy everything (skip existing)
#   ./setup.sh cluster        # k3d cluster only
#   ./setup.sh gateway        # kgateway + agentgateway only
#   ./setup.sh keycloak       # Keycloak only
#   ./setup.sh observability  # OTel + Jaeger + Grafana only
#   ./setup.sh mcp-servers    # MCP test servers only

set -euo pipefail

# Chart versions
AGENTGATEWAY_VERSION="${AGENTGATEWAY_VERSION:-v1.0.0-alpha.2}"

GREEN='\033[0;32m'
YELLOW='\033[0;33m'
RED='\033[0;31m'
CYAN='\033[0;36m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

# ──────────────────────────────────────────────────────────
# Helper functions
# ──────────────────────────────────────────────────────────

info()  { echo -e "${CYAN}▸ $*${NC}"; }
ok()    { echo -e "${GREEN}  ✓ $*${NC}"; }
skip()  { echo -e "${YELLOW}  ⊘ $* (already exists, skipping)${NC}"; }
err()   { echo -e "${RED}  ✗ $*${NC}"; }

# Check if a kubectl context is available and responsive
has_cluster() {
    kubectl cluster-info &>/dev/null
}

# Check if a Helm release exists in a namespace
has_helm_release() {
    local release="$1" ns="$2"
    helm status "$release" -n "$ns" &>/dev/null
}

# Check if a namespace exists
has_namespace() {
    kubectl get namespace "$1" &>/dev/null
}

# Check if a pod with a label is running in a namespace
has_running_pod() {
    local label="$1" ns="$2"
    kubectl get pods -n "$ns" -l "$label" --field-selector=status.phase=Running -o name 2>/dev/null | grep -q .
}

# Wait for a deployment to be ready
wait_ready() {
    local deploy="$1" ns="$2" timeout="${3:-120}"
    kubectl rollout status deployment/"$deploy" -n "$ns" --timeout="${timeout}s" 2>/dev/null
}

# ──────────────────────────────────────────────────────────
# Component: Kubernetes Cluster
# ──────────────────────────────────────────────────────────

deploy_cluster() {
    local CLUSTER_NAME="mcp-zero-trust"
    info "Checking for k3d cluster '$CLUSTER_NAME'..."

    # Check specifically for the demo cluster, not just any cluster
    if k3d cluster list 2>/dev/null | grep -q "$CLUSTER_NAME"; then
        # Switch to the demo cluster context
        kubectl config use-context "k3d-${CLUSTER_NAME}" &>/dev/null || true
        skip "k3d cluster '$CLUSTER_NAME'"
        return 0
    fi

    info "Creating k3d cluster '$CLUSTER_NAME'..."

    # Check if k3d is installed
    if ! command -v k3d &>/dev/null; then
        err "k3d is not installed. Install it from https://k3d.io"
        return 1
    fi

    # Create local registry if it doesn't exist
    if ! k3d registry list 2>/dev/null | grep -q mcp-registry; then
        k3d registry create mcp-registry --port 5111
    fi

    # Create cluster using config if available, otherwise with defaults
    if [[ -f "$ROOT_DIR/deploy/k3d/cluster-config.yaml" ]]; then
        k3d cluster create --config "$ROOT_DIR/deploy/k3d/cluster-config.yaml"
    else
        k3d cluster create "$CLUSTER_NAME" \
            --registry-use k3d-mcp-registry:5111 \
            --agents 2 \
            --k3s-arg "--disable=traefik@server:0"
    fi

    ok "k3d cluster '$CLUSTER_NAME' created"
}

# ──────────────────────────────────────────────────────────
# Component: Gateway API + kgateway + agentgateway
# ──────────────────────────────────────────────────────────

deploy_gateway() {
    info "Checking Gateway API components..."

    # Gateway API CRDs
    if kubectl get crd gateways.gateway.networking.k8s.io &>/dev/null; then
        skip "Gateway API CRDs installed"
    else
        info "Installing Gateway API CRDs..."
        kubectl apply -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.4.0/standard-install.yaml
        ok "Gateway API CRDs installed"
    fi

    # agentgateway CRDs
    if has_helm_release "agentgateway-crds" "agentgateway-system"; then
        skip "agentgateway CRDs"
    else
        info "Installing agentgateway CRDs (${AGENTGATEWAY_VERSION})..."
        helm install agentgateway-crds oci://ghcr.io/agentgateway/charts/agentgateway-crds \
            --version "$AGENTGATEWAY_VERSION" \
            -n agentgateway-system --create-namespace
        ok "agentgateway CRDs installed"
    fi

    # agentgateway
    if has_helm_release "agentgateway" "agentgateway-system"; then
        skip "agentgateway"
    else
        info "Installing agentgateway (${AGENTGATEWAY_VERSION})..."
        local values_file="$ROOT_DIR/deploy/helm-values/agentgateway-values.yaml"
        if [[ -f "$values_file" ]]; then
            helm install agentgateway oci://ghcr.io/agentgateway/charts/agentgateway \
                --version "$AGENTGATEWAY_VERSION" \
                -n agentgateway-system --create-namespace \
                -f "$values_file"
        else
            helm install agentgateway oci://ghcr.io/agentgateway/charts/agentgateway \
                --version "$AGENTGATEWAY_VERSION" \
                -n agentgateway-system --create-namespace
        fi
        ok "agentgateway installed"
    fi

    # Deploy Gateway API resources (Gateway, HTTPRoute, AgentgatewayBackend)
    info "Applying Gateway API resources..."
    local gw_manifest="$ROOT_DIR/deploy/manifests/gateway-api.yaml"
    if [[ -f "$gw_manifest" ]]; then
        kubectl apply -f "$gw_manifest"
        ok "Gateway API resources applied"
    fi

    # Store policy reference configs as ConfigMap (for documentation / inspection)
    info "Storing agentgateway policy reference..."
    local config_dir="$ROOT_DIR/config/agentgateway"
    if [[ -f "$config_dir/config.yaml" ]]; then
        kubectl create configmap agentgateway-config \
            -n agentgateway-system \
            --from-file=config.yaml="$config_dir/config.yaml" \
            --from-file=jwt-policy.yaml="$config_dir/jwt-policy.yaml" \
            --from-file=rbac-policy.yaml="$config_dir/rbac-policy.yaml" \
            --from-file=telemetry-policy.yaml="$config_dir/telemetry-policy.yaml" \
            --dry-run=client -o yaml | kubectl apply -f -
        ok "agentgateway policy reference stored"
    fi
}

# ──────────────────────────────────────────────────────────
# Component: Keycloak
# ──────────────────────────────────────────────────────────

deploy_keycloak() {
    info "Checking Keycloak..."

    if kubectl get deployment keycloak -n keycloak &>/dev/null; then
        skip "Keycloak"
    else
        info "Installing Keycloak (quay.io/keycloak/keycloak — dev mode)..."
        # Uses raw manifest for simplicity. For Helm chart alternative, use:
        #   helm install keycloak oci://registry-1.docker.io/bitnamicharts/keycloak \
        #       -n keycloak --create-namespace \
        #       -f "$ROOT_DIR/deploy/helm-values/keycloak-values.yaml"
        kubectl apply -f "$ROOT_DIR/deploy/manifests/keycloak.yaml"
        ok "Keycloak manifest applied"
    fi

    # Wait and configure realm
    info "Waiting for Keycloak to be ready..."
    kubectl rollout status deployment/keycloak -n keycloak --timeout=180s

    info "Configuring Keycloak realm..."
    configure_keycloak_realm
}

configure_keycloak_realm() {
    local KC_POD
    KC_POD=$(kubectl get pods -n keycloak -l app.kubernetes.io/name=keycloak -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)

    if [[ -z "$KC_POD" ]]; then
        err "Keycloak pod not found. Realm configuration skipped."
        return 0
    fi

    # kcadm.sh path in official quay.io image
    local KCADM="/opt/keycloak/bin/kcadm.sh"

    # Check if realm already exists
    if kubectl exec -n keycloak "$KC_POD" -- \
        "$KCADM" get realms/mcp-agents \
        --server http://localhost:8080 \
        --realm master --user admin --password demo &>/dev/null; then
        skip "Keycloak mcp-agents realm"
        return 0
    fi

    info "Creating mcp-agents realm and clients..."

    # Configure via kcadm.sh commands
    # Creates: realm, clients with audience mapper, realm roles,
    # service account role assignments, and roles client scope
    kubectl exec -n keycloak "$KC_POD" -- bash -c '
        KCADM="/opt/keycloak/bin/kcadm.sh"
        SERVER="--server http://localhost:8080 --realm master --user admin --password demo"

        # ── Realm ──
        $KCADM create realms $SERVER -s realm=mcp-agents -s enabled=true

        # ── Clients ──
        for CLIENT_ID in read-agent admin-agent; do
            $KCADM create clients -r mcp-agents $SERVER \
                -s clientId=$CLIENT_ID -s enabled=true \
                -s clientAuthenticatorType=client-secret \
                -s secret=${CLIENT_ID}-secret \
                -s serviceAccountsEnabled=true \
                -s "defaultClientScopes=[\"openid\"]" \
                -s "attributes={\"access.token.lifespan\": \"300\"}"

            # Add audience mapper (adds "agentgateway" to aud claim)
            CID=$($KCADM get clients -r mcp-agents $SERVER \
                -q clientId=$CLIENT_ID --fields id --format csv --noquotes 2>/dev/null | tail -1)
            $KCADM create clients/$CID/protocol-mappers/models -r mcp-agents $SERVER \
                -s name=agentgateway-audience \
                -s protocol=openid-connect \
                -s protocolMapper=oidc-audience-mapper \
                -s "config={\"included.client.audience\":\"agentgateway\",\"id.token.claim\":\"false\",\"access.token.claim\":\"true\"}"
        done

        # ── Realm roles ──
        $KCADM create roles -r mcp-agents $SERVER -s name=read-agent
        $KCADM create roles -r mcp-agents $SERVER -s name=admin-agent

        # ── Assign roles to service accounts ──
        $KCADM add-roles -r mcp-agents $SERVER \
            --uusername service-account-read-agent --rolename read-agent
        $KCADM add-roles -r mcp-agents $SERVER \
            --uusername service-account-admin-agent --rolename admin-agent

        # ── Add "roles" client scope to both clients ──
        # This ensures realm_access.roles appears in the JWT token
        ROLES_SCOPE_ID=$($KCADM get client-scopes -r mcp-agents $SERVER \
            --fields id,name --format csv --noquotes 2>/dev/null | grep ",roles$" | cut -d, -f1)
        if [ -n "$ROLES_SCOPE_ID" ]; then
            for CLIENT_ID in read-agent admin-agent; do
                CID=$($KCADM get clients -r mcp-agents $SERVER \
                    -q clientId=$CLIENT_ID --fields id --format csv --noquotes 2>/dev/null | tail -1)
                $KCADM update clients/$CID/default-client-scopes/$ROLES_SCOPE_ID -r mcp-agents $SERVER
            done
        fi
    '
    ok "Keycloak realm configured"
}

# ──────────────────────────────────────────────────────────
# Component: Observability (OTel + Jaeger + Grafana)
# ──────────────────────────────────────────────────────────

deploy_observability() {
    info "Checking observability stack..."

    # OTel Collector
    if has_helm_release "otel-collector" "observability"; then
        skip "OTel Collector"
    else
        info "Installing OTel Collector..."
        local otel_config="$ROOT_DIR/config/otel-collector/config.yaml"
        if [[ -f "$otel_config" ]]; then
            kubectl create namespace observability --dry-run=client -o yaml | kubectl apply -f -
            kubectl apply -f "$otel_config" -n observability
        fi
        local values_file="$ROOT_DIR/deploy/helm-values/otel-collector-values.yaml"
        if [[ -f "$values_file" ]]; then
            helm install otel-collector open-telemetry/opentelemetry-collector \
                -n observability --create-namespace \
                -f "$values_file"
        else
            info "OTel Collector helm values not found, skipping Helm install."
        fi
        ok "OTel Collector installed"
    fi

    # Jaeger
    if has_helm_release "jaeger" "observability"; then
        skip "Jaeger"
    else
        info "Installing Jaeger..."
        local values_file="$ROOT_DIR/deploy/helm-values/jaeger-values.yaml"
        if [[ -f "$values_file" ]]; then
            helm install jaeger jaegertracing/jaeger -n observability --create-namespace \
                -f "$values_file"
        else
            helm install jaeger jaegertracing/jaeger -n observability --create-namespace \
                --set allInOne.enabled=true
        fi
        ok "Jaeger installed"
    fi

    # Grafana
    if has_helm_release "grafana" "observability"; then
        skip "Grafana"
    else
        info "Installing Grafana..."
        local values_file="$ROOT_DIR/deploy/helm-values/grafana-values.yaml"
        if [[ -f "$values_file" ]]; then
            helm install grafana grafana/grafana -n observability --create-namespace \
                -f "$values_file"
        else
            helm install grafana grafana/grafana -n observability --create-namespace \
                --set adminPassword=demo
        fi

        # Import dashboard if available
        local dashboard="$ROOT_DIR/config/grafana/dashboard.json"
        if [[ -f "$dashboard" ]]; then
            info "Importing Grafana dashboard..."
            kubectl create configmap grafana-mcp-dashboard \
                -n observability \
                --from-file=dashboard.json="$dashboard" \
                --dry-run=client -o yaml | kubectl apply -f -
        fi
        ok "Grafana installed"
    fi
}

# ──────────────────────────────────────────────────────────
# Component: MCP Test Servers
# ──────────────────────────────────────────────────────────

deploy_mcp_servers() {
    info "Checking MCP test servers..."

    local manifest="$ROOT_DIR/deploy/manifests/mcp-servers.yaml"
    if [[ ! -f "$manifest" ]]; then
        err "MCP server manifests not found at $manifest"
        return 1
    fi

    # Check if trusted server is already running
    if has_running_pod "app=mcp-trusted" "default"; then
        skip "Trusted MCP server"
    else
        info "Deploying MCP test servers..."
        kubectl apply -f "$manifest"
        ok "MCP servers deployed"
    fi
}

# ──────────────────────────────────────────────────────────
# Helm repo setup
# ──────────────────────────────────────────────────────────

ensure_helm_repos() {
    info "Checking Helm repositories..."

    local repos_needed=()
    if ! helm repo list 2>/dev/null | grep -q jaegertracing; then
        repos_needed+=("jaegertracing=https://jaegertracing.github.io/helm-charts")
    fi
    if ! helm repo list 2>/dev/null | grep -q grafana; then
        repos_needed+=("grafana=https://grafana.github.io/helm-charts")
    fi
    if ! helm repo list 2>/dev/null | grep -q open-telemetry; then
        repos_needed+=("open-telemetry=https://open-telemetry.github.io/opentelemetry-helm-charts")
    fi

    if [[ ${#repos_needed[@]} -eq 0 ]]; then
        skip "All Helm repositories"
    else
        for repo in "${repos_needed[@]}"; do
            local name="${repo%%=*}"
            local url="${repo#*=}"
            helm repo add "$name" "$url"
        done
        helm repo update
        ok "Helm repositories added"
    fi
}

# ──────────────────────────────────────────────────────────
# Main
# ──────────────────────────────────────────────────────────

main() {
    local component="${1:-all}"

    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${CYAN}  Securing AI Agents on Kubernetes — Setup${NC}"
    echo -e "${CYAN}  Component: ${component}${NC}"
    echo -e "${CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""

    case "$component" in
        cluster)
            deploy_cluster
            ;;
        gateway)
            deploy_gateway
            ;;
        keycloak)
            deploy_keycloak
            ;;
        observability)
            ensure_helm_repos
            deploy_observability
            ;;
        mcp-servers)
            deploy_mcp_servers
            ;;
        all)
            deploy_cluster
            ensure_helm_repos
            deploy_gateway
            deploy_keycloak
            deploy_observability
            deploy_mcp_servers
            ;;
        *)
            err "Unknown component: $component"
            echo "Usage: $0 {all|cluster|gateway|keycloak|observability|mcp-servers}"
            exit 1
            ;;
    esac

    echo ""
    echo -e "${GREEN}━━━ Setup complete ━━━${NC}"
}

main "$@"
