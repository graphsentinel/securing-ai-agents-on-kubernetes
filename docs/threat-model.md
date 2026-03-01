# Threat Model

## Framework

This threat model maps to the [OWASP Agentic AI Top 10](https://owasp.org/www-project-agentic-ai-top-10/) — the emerging standard for AI agent security risks.

## Threat Matrix

| OWASP Risk | Description | Demo Scenario | Defense in This Architecture | Residual Risk |
|-----------|-------------|---------------|------------------------------|---------------|
| **A01: Prompt Injection** | Adversary injects instructions via tool descriptions or data | Scenario 2: Tool Poisoning | RBAC allowlist blocks unknown tools; only whitelisted tools can execute | LLM may still process poisoned descriptions before tool call is blocked |
| **A02: Broken Access Control** | Agent exceeds its intended permissions | Scenario 1: RBAC Bypass | Per-tool RBAC with deny-by-default; read-agent cannot call write tools | Misconfigured CEL expressions could grant excessive access |
| **A03: Tool Misuse** | Authorized tool used in unintended ways | — | JWT audience/scope validation + RBAC | Tool argument validation is out of scope (application layer) |
| **A04: Insecure Output** | Agent returns sensitive data to unauthorized consumers | — | Per-request JWT validation prevents unauthorized access | Output filtering requires application-level logic |
| **A05: Insufficient Logging** | Security events not captured or visible | All scenarios | OTel tracing on every tool call + Grafana dashboards | Alerting rules need tuning for production |
| **A06: Excessive Permissions** | Long-lived tokens, over-privileged agents | Scenario 4: Cascading Failure | Keycloak short-TTL tokens (5 min), role-specific client credentials | Token theft within TTL window still possible |
| **A07: Identification and Authentication Failures** | No token, tampered token, stolen session | Scenario 3: Authentication Bypass | JWT + JWKS signature validation per request; session IDs are not credentials | — |
| **A08: Lack of Human Oversight** | No human-in-the-loop for critical actions | — | Out of scope (application layer decision) | — |
| **A09: Supply Chain** | Compromised MCP server or dependency | Scenario 2: Poisoned server | RBAC allowlist + container image verification | Full supply chain requires signing + SBOM |
| **A10: Insufficient Sandboxing** | Agent process escapes isolation | — | Kubernetes namespace isolation + pod security | Container escape requires additional hardening |

## Attack Scenarios Mapped

### Scenario 1: RBAC Bypass → A02
- **Attacker goal**: read-agent invokes `get-env` (forbidden tool)
- **Defense**: CEL RBAC policy filters tool from tools/list and blocks tools/call → "Unknown tool"
- **Validation**: `make scenario-1`

### Scenario 2: Tool Poisoning → A01 + A09
- **Attacker goal**: Poisoned tool description tricks LLM into exfiltrating data
- **Defense**: Tool not in allowlist → blocked before LLM processes description
- **Validation**: `make scenario-2`

### Scenario 3: Authentication Bypass → A07
- **Attacker goal**: Access MCP server without valid JWT (no token, tampered token, stolen session)
- **Defense**: JWT + JWKS validation on every request → 401 Unauthorized
- **Validation**: `make scenario-3`

### Scenario 4: Cascading Failure → A02 + A07 + A06
- **Attacker goal**: Chain RBAC bypass + auth bypass + token tamper + session forge
- **Defense**: Each layer blocks independently — no cascading compromise (defense-in-depth)
- **Validation**: `make scenario-4`
