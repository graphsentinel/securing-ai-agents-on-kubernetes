# Scenario 1: RBAC Bypass Attempt

## OWASP Risk
A02: Broken Access Control

## Description
A `read-agent` attempts to invoke a forbidden tool (`get-env`) that exposes
server environment variables (including Kubernetes secrets). The agentgateway
CEL policy filters the tool from the agent's visible tool list and blocks
execution.

## What This Proves
- Tool-level RBAC works at the MCP protocol layer
- Unlike Envoy or Istio, agentgateway understands MCP tool names — it doesn't just see `POST /mcp`
- Least-privilege is enforced per agent identity (JWT `azp` claim)
- RBAC filtering works both on `tools/list` (tool hidden) and `tools/call` (execution blocked)

## CEL Policy
```yaml
authorization:
  action: Deny
  policy:
    matchExpressions:
      - "jwt.azp == 'read-agent' && !(mcp.tool.name in ['echo', 'get-sum', 'get-tiny-image'])"
```

## Steps
1. Get a JWT token for `read-agent` from Keycloak
2. Initialize MCP session via gateway
3. `tools/list` — read-agent sees only 3 tools (echo, get-sum, get-tiny-image)
4. Call `echo` — succeeds (200)
5. Call `get-env` — blocked ("Unknown tool" error, tool filtered by RBAC)
