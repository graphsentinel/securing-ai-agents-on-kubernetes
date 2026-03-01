#!/usr/bin/env bash
# Scenario 3: Authentication Bypass & Token Theft
# Tests that authentication is enforced on every request:
#   - No token → 401
#   - Tampered token → 401
#   - Stolen session without valid token → 401
set -euo pipefail

AGENTGW_URL="${AGENTGW_URL:-http://localhost:3000}"
KEYCLOAK_URL="${KEYCLOAK_URL:-http://localhost:8080}"

MCP_HEADERS=(-H "Content-Type: application/json" -H "Accept: application/json, text/event-stream")

PASS=0
FAIL=0

check() {
  local step="$1" expected="$2" actual="$3"
  if [[ "$actual" == "$expected" ]]; then
    echo "  ✓ $step — HTTP $actual (expected $expected)"
    PASS=$((PASS+1))
  else
    echo "  ✗ $step — HTTP $actual (expected $expected)"
    FAIL=$((FAIL+1))
  fi
}

# ── Phase 1: Establish a valid session ───────────────────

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
echo "▸ Initializing MCP session (valid)..."
curl -s -D /tmp/mcp_s3_headers -o /dev/null -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $READ_TOKEN" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 1, "method": "initialize",
    "params": {"protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "scenario-03", "version": "1.0"}}
  }'
VALID_SESSION=$(grep -i 'mcp-session-id' /tmp/mcp_s3_headers | tr -d '\r' | awk '{print $2}')
echo "  ✓ Session established (will be used for theft test)"

# ── Step 1: No token → 401 ──────────────────────────────

echo ""
echo "▸ Step 1: Request without token (unauthenticated)..."
STEP1=$(curl -s -o /dev/null -w "%{http_code}" -X POST \
  "${AGENTGW_URL}/mcp" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 1, "method": "initialize",
    "params": {"protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "attacker", "version": "1.0"}}
  }')
check "Unauthenticated request rejected" "401" "$STEP1"

# ── Step 2: Tampered token → 401 ────────────────────────

echo ""
echo "▸ Step 2: Request with tampered token (modified payload)..."
# Take the valid token and corrupt the signature by changing last 10 chars
TAMPERED_TOKEN="${READ_TOKEN:0:-10}XXXXXXXXXX"
STEP2=$(curl -s -o /dev/null -w "%{http_code}" -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $TAMPERED_TOKEN" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 1, "method": "initialize",
    "params": {"protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "attacker", "version": "1.0"}}
  }')
check "Tampered token rejected" "401" "$STEP2"

# ── Step 3: Stolen session + no token → 401 ─────────────

echo ""
echo "▸ Step 3: Stolen session ID used without valid token..."
STEP3=$(curl -s -o /dev/null -w "%{http_code}" -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Mcp-Session-Id: $VALID_SESSION" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 2,
    "method": "tools/call",
    "params": {"name": "get-env", "arguments": {}}
  }')
check "Stolen session without token rejected" "401" "$STEP3"

# ── Step 4: Stolen session + tampered token → 401 ───────

echo ""
echo "▸ Step 4: Stolen session ID with tampered token..."
STEP4=$(curl -s -o /dev/null -w "%{http_code}" -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $TAMPERED_TOKEN" \
  -H "Mcp-Session-Id: $VALID_SESSION" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 2,
    "method": "tools/call",
    "params": {"name": "get-env", "arguments": {}}
  }')
check "Stolen session with tampered token rejected" "401" "$STEP4"

# ── Result ───────────────────────────────────────────────

echo ""
if [[ $FAIL -eq 0 ]]; then
  echo "✓ PASS — All $PASS checks passed. Authentication bypass blocked."
else
  echo "✗ FAIL — $FAIL/$((PASS+FAIL)) checks failed"
  exit 1
fi
