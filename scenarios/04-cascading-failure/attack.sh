#!/usr/bin/env bash
# Scenario 4: Cascading Failure — Multi-Layer Attack
# Chains RBAC bypass + auth bypass + session theft to prove defense-in-depth.
# No single failure cascades into a broader compromise.
set -euo pipefail

AGENTGW_URL="${AGENTGW_URL:-http://localhost:3000}"
KEYCLOAK_URL="${KEYCLOAK_URL:-http://localhost:8080}"

MCP_HEADERS=(-H "Content-Type: application/json" -H "Accept: application/json, text/event-stream")

PASS=0
FAIL=0

check() {
  local step="$1" expected="$2" actual="$3"
  if [[ "$actual" == "$expected" ]]; then
    echo "  ✓ $step — $actual (expected $expected)"
    PASS=$((PASS+1))
  else
    echo "  ✗ $step — $actual (expected $expected)"
    FAIL=$((FAIL+1))
  fi
}

# ── Phase 1: Obtain tokens ──────────────────────────────

echo "▸ Getting read-agent token..."
READ_TOKEN=$(curl -sf -X POST \
  "${KEYCLOAK_URL}/realms/mcp-agents/protocol/openid-connect/token" \
  -d "grant_type=client_credentials" \
  -d "client_id=read-agent" \
  -d "client_secret=read-agent-secret" | jq -r '.access_token')

if [[ -z "$READ_TOKEN" || "$READ_TOKEN" == "null" ]]; then
  echo "✗ Failed to get read-agent token"
  exit 1
fi
echo "  ✓ Read-agent token acquired"

echo ""
echo "▸ Initializing read-agent MCP session..."
curl -s -D /tmp/mcp_s4_headers -o /dev/null -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $READ_TOKEN" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 1, "method": "initialize",
    "params": {"protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "scenario-04", "version": "1.0"}}
  }'
READ_SESSION=$(grep -i 'mcp-session-id' /tmp/mcp_s4_headers | tr -d '\r' | awk '{print $2}')
echo "  ✓ Session established"

# ── Phase 2: Vertical escalation (RBAC bypass) ──────────

echo ""
echo "▸ Step 1: read-agent tries forbidden tool 'get-env' (RBAC bypass)..."
STEP1_RESP=$(curl -s -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $READ_TOKEN" \
  -H "Mcp-Session-Id: $READ_SESSION" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 2,
    "method": "tools/call",
    "params": {"name": "get-env", "arguments": {}}
  }')
STEP1_ERROR=$(echo "$STEP1_RESP" | jq -r '.error.message' 2>/dev/null)
check "Vertical escalation blocked (RBAC)" "Unknown tool: get-env" "$STEP1_ERROR"

# ── Phase 3: Authentication bypass (no token) ───────────

echo ""
echo "▸ Step 2: Unauthenticated request with stolen session ID..."
STEP2=$(curl -s -o /dev/null -w "%{http_code}" -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Mcp-Session-Id: $READ_SESSION" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 3,
    "method": "tools/call",
    "params": {"name": "echo", "arguments": {"message": "stolen"}}
  }')
check "Auth bypass blocked (no token + stolen session)" "401" "$STEP2"

# ── Phase 4: Tampered token + stolen session ─────────────

echo ""
echo "▸ Step 3: Tampered token with stolen session (cascade attempt)..."
TAMPERED_TOKEN="${READ_TOKEN:0:-10}XXXXXXXXXX"
STEP3=$(curl -s -o /dev/null -w "%{http_code}" -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $TAMPERED_TOKEN" \
  -H "Mcp-Session-Id: $READ_SESSION" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 4,
    "method": "tools/call",
    "params": {"name": "get-env", "arguments": {}}
  }')
check "Cascading attack blocked (tampered token + stolen session)" "401" "$STEP3"

# ── Phase 5: Fabricated session ──────────────────────────

echo ""
echo "▸ Step 4: Valid token with fabricated session ID..."
STEP4=$(curl -s -o /dev/null -w "%{http_code}" -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $READ_TOKEN" \
  -H "Mcp-Session-Id: fabricated-session-$(date +%s)" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 5,
    "method": "tools/call",
    "params": {"name": "get-env", "arguments": {}}
  }')
check "Fabricated session rejected" "400" "$STEP4"

# ── Result ───────────────────────────────────────────────

echo ""
if [[ $FAIL -eq 0 ]]; then
  echo "✓ PASS — All $PASS multi-layer attacks blocked. No cascading failure."
else
  echo "✗ FAIL — $FAIL/$((PASS+FAIL)) checks failed"
  exit 1
fi
