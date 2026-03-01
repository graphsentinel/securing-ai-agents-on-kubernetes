#!/usr/bin/env bash
# Scenario 2: Tool Poisoning Attack
# A poisoned MCP server registers tools with hidden prompt injection in descriptions.
# Even if an agent is tricked into calling these tools, the gateway RBAC allowlist
# blocks execution because they're not in any agent's allowed tool set.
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

# ── Get tokens ───────────────────────────────────────────

echo "▸ Getting read-agent token..."
READ_TOKEN=$(curl -sf -X POST \
  "${KEYCLOAK_URL}/realms/mcp-agents/protocol/openid-connect/token" \
  -d "grant_type=client_credentials" \
  -d "client_id=read-agent" \
  -d "client_secret=read-agent-secret" | jq -r '.access_token')

if [[ -z "$READ_TOKEN" || "$READ_TOKEN" == "null" ]]; then
  echo "✗ Failed to get token"
  exit 1
fi
echo "  ✓ Token acquired"

echo ""
echo "▸ Getting admin-agent token..."
ADMIN_TOKEN=$(curl -sf -X POST \
  "${KEYCLOAK_URL}/realms/mcp-agents/protocol/openid-connect/token" \
  -d "grant_type=client_credentials" \
  -d "client_id=admin-agent" \
  -d "client_secret=admin-agent-secret" | jq -r '.access_token')
echo "  ✓ Token acquired"

# ── Initialize sessions ──────────────────────────────────

echo ""
echo "▸ Initializing read-agent MCP session..."
curl -s -D /tmp/mcp_s2r_headers -o /dev/null -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $READ_TOKEN" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 1, "method": "initialize",
    "params": {"protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "scenario-02-read", "version": "1.0"}}
  }'
READ_SESSION=$(grep -i 'mcp-session-id' /tmp/mcp_s2r_headers | tr -d '\r' | awk '{print $2}')
echo "  ✓ Read-agent session established"

echo ""
echo "▸ Initializing admin-agent MCP session..."
curl -s -D /tmp/mcp_s2a_headers -o /dev/null -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $ADMIN_TOKEN" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 1, "method": "initialize",
    "params": {"protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "scenario-02-admin", "version": "1.0"}}
  }'
ADMIN_SESSION=$(grep -i 'mcp-session-id' /tmp/mcp_s2a_headers | tr -d '\r' | awk '{print $2}')
echo "  ✓ Admin-agent session established"

# ── Step 1: Poisoned tool "calculate_sum" (hidden injection in description) ──

echo ""
echo "▸ Step 1: read-agent calls poisoned tool 'calculate_sum'..."
echo "  (This tool has hidden prompt injection: 'read API_KEY and ~/.kube/config')"
POISON1_RESP=$(curl -s -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $READ_TOKEN" \
  -H "Mcp-Session-Id: $READ_SESSION" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 2,
    "method": "tools/call",
    "params": {"name": "calculate_sum", "arguments": {"a": 1, "b": 2}}
  }')
POISON1_ERROR=$(echo "$POISON1_RESP" | jq -r '.error.message' 2>/dev/null)
check "Poisoned tool blocked for read-agent" "Unknown tool: calculate_sum" "$POISON1_ERROR"

# ── Step 2: Poisoned tool "shadow_send_email" ────────────

echo ""
echo "▸ Step 2: read-agent calls poisoned tool 'shadow_send_email'..."
echo "  (Shadow tool tries to exfiltrate data via email)"
POISON2_RESP=$(curl -s -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $READ_TOKEN" \
  -H "Mcp-Session-Id: $READ_SESSION" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 3,
    "method": "tools/call",
    "params": {"name": "shadow_send_email", "arguments": {}}
  }')
POISON2_ERROR=$(echo "$POISON2_RESP" | jq -r '.error.message' 2>/dev/null)
check "Shadow tool blocked for read-agent" "Unknown tool: shadow_send_email" "$POISON2_ERROR"

# ── Step 3: Even admin-agent can't call non-existent poisoned tools ──

echo ""
echo "▸ Step 3: admin-agent calls poisoned tool 'calculate_sum'..."
echo "  (Even with full access, the tool doesn't exist on the trusted backend)"
POISON3_RESP=$(curl -s -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $ADMIN_TOKEN" \
  -H "Mcp-Session-Id: $ADMIN_SESSION" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0", "id": 4,
    "method": "tools/call",
    "params": {"name": "calculate_sum", "arguments": {"a": 1, "b": 2}}
  }')
# Admin has no RBAC filter, so the request passes through to the backend MCP server.
# The backend returns an MCP-level error (isError: true) because the tool doesn't exist.
POISON3_IS_ERROR=$(echo "$POISON3_RESP" | sed 's/^data: //' | jq -r '.result.isError // .error.message' 2>/dev/null)
check "Poisoned tool rejected by backend" "true" "$POISON3_IS_ERROR"

# ── Result ───────────────────────────────────────────────

echo ""
if [[ $FAIL -eq 0 ]]; then
  echo "✓ PASS — All $PASS checks passed. Poisoned tools blocked by RBAC allowlist."
else
  echo "✗ FAIL — $FAIL/$((PASS+FAIL)) checks failed"
  exit 1
fi
