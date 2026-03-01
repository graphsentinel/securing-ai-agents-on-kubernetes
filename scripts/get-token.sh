#!/usr/bin/env bash
# get-token.sh — Get JWT tokens from Keycloak
# Usage:
#   ./get-token.sh                # Show both tokens
#   ./get-token.sh read-agent     # Show only read-agent token
#   ./get-token.sh admin-agent    # Show only admin-agent token
set -euo pipefail

KEYCLOAK_URL="${KEYCLOAK_URL:-http://localhost:8080}"
REALM="mcp-agents"

GREEN='\033[0;32m'
CYAN='\033[0;36m'
NC='\033[0m'

get_token() {
    local client_id="$1"
    local client_secret="$2"

    local token
    token=$(curl -sf -X POST \
        "${KEYCLOAK_URL}/realms/${REALM}/protocol/openid-connect/token" \
        -d "grant_type=client_credentials" \
        -d "client_id=${client_id}" \
        -d "client_secret=${client_secret}" | jq -r '.access_token')

    if [[ -z "$token" || "$token" == "null" ]]; then
        echo "ERROR: Failed to get token for ${client_id}" >&2
        return 1
    fi

    echo "$token"
}

show_token() {
    local client_id="$1"
    local client_secret="$2"

    echo -e "${CYAN}▸ ${client_id}${NC}"
    local token
    token=$(get_token "$client_id" "$client_secret")
    echo -e "${GREEN}$token${NC}"
    echo ""

    # Decode and show claims
    echo "  Claims:"
    echo "$token" | cut -d. -f2 | base64 -d 2>/dev/null | jq -r '
        "  iss: \(.iss)\n  sub: \(.sub)\n  exp: \(.exp) (\(.exp - now | floor)s remaining)\n  roles: \(.realm_access.roles // [] | join(", "))"
    ' 2>/dev/null || echo "  (could not decode)"
    echo ""
}

agent="${1:-}"

case "$agent" in
    read-agent)
        get_token "read-agent" "read-agent-secret"
        ;;
    admin-agent)
        get_token "admin-agent" "admin-agent-secret"
        ;;
    "")
        echo "━━━ Keycloak JWT Tokens ━━━"
        echo ""
        show_token "read-agent" "read-agent-secret"
        show_token "admin-agent" "admin-agent-secret"
        ;;
    *)
        echo "Usage: $0 [read-agent|admin-agent]"
        echo ""
        echo "  No argument: show both tokens with decoded claims"
        echo "  read-agent:  output only the read-agent token (for piping)"
        echo "  admin-agent: output only the admin-agent token (for piping)"
        exit 1
        ;;
esac
