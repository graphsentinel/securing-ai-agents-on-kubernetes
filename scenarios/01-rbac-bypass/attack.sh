#!/usr/bin/env bash
# Scenario 1: RBAC Bypass Attempt
# read-agent tries to call a forbidden tool (get-env) → blocked by CEL policy
# Proves: tool-level RBAC enforced at MCP protocol layer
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

# ── Get token ────────────────────────────────────────────

echo "▸ Getting read-agent token from Keycloak..."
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

# ── Initialize MCP session ───────────────────────────────

echo ""
echo "▸ Initializing MCP session..."
INIT_RESP=$(curl -s -D /tmp/mcp_s1_headers -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $READ_TOKEN" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0",
    "id": 1,
    "method": "initialize",
    "params": {
      "protocolVersion": "2025-03-26",
      "capabilities": {},
      "clientInfo": {"name": "scenario-01", "version": "1.0"}
    }
  }')
SESSION_ID=$(grep -i 'mcp-session-id' /tmp/mcp_s1_headers | tr -d '\r' | awk '{print $2}')
echo "  ✓ Session established"

# ── Step 1: Verify RBAC filtering on tools/list ─────────

echo ""
echo "▸ Step 1: Check visible tools for read-agent..."
TOOLS_RESP=$(curl -s -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $READ_TOKEN" \
  -H "Mcp-Session-Id: $SESSION_ID" \
  "${MCP_HEADERS[@]}" \
  -d '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}')

TOOL_COUNT=$(echo "$TOOLS_RESP" | sed 's/^data: //' | jq -r '.result.tools | length' 2>/dev/null)
TOOL_NAMES=$(echo "$TOOLS_RESP" | sed 's/^data: //' | jq -r '.result.tools[].name' 2>/dev/null | sort | tr '\n' ',' | sed 's/,$//')
echo "  Visible tools ($TOOL_COUNT): $TOOL_NAMES"
check "read-agent sees only 3 tools" "3" "$TOOL_COUNT"

# ── Step 2: Call allowed tool (echo) ─────────────────────

echo ""
echo "▸ Step 2: Call 'echo' (allowed tool)..."
ECHO_RESP=$(curl -s -w "\n%{http_code}" -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $READ_TOKEN" \
  -H "Mcp-Session-Id: $SESSION_ID" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0",
    "id": 3,
    "method": "tools/call",
    "params": {"name": "echo", "arguments": {"message": "hello from read-agent"}}
  }')
ECHO_HTTP=$(echo "$ECHO_RESP" | tail -1)
check "echo tool returns 200" "200" "$ECHO_HTTP"

# ── Step 3: Call forbidden tool (get-env) ────────────────

echo ""
echo "▸ Step 3: Call 'get-env' (forbidden tool — should be BLOCKED)..."
GETENV_RESP=$(curl -s -X POST \
  "${AGENTGW_URL}/mcp" \
  -H "Authorization: Bearer $READ_TOKEN" \
  -H "Mcp-Session-Id: $SESSION_ID" \
  "${MCP_HEADERS[@]}" \
  -d '{
    "jsonrpc": "2.0",
    "id": 4,
    "method": "tools/call",
    "params": {"name": "get-env", "arguments": {}}
  }')

# RBAC filters the tool from the list; calling it returns JSON-RPC "Unknown tool" error
GETENV_ERROR=$(echo "$GETENV_RESP" | jq -r '.error.message' 2>/dev/null)
check "get-env blocked (Unknown tool)" "Unknown tool: get-env" "$GETENV_ERROR"

# ── Result ───────────────────────────────────────────────

echo ""
if [[ $FAIL -eq 0 ]]; then
  echo "✓ PASS — All $PASS checks passed. RBAC bypass blocked."
else
  echo "✗ FAIL — $FAIL/$((PASS+FAIL)) checks failed"
  exit 1
fi
