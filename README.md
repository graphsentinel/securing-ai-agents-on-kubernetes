# Securing AI Agents on Kubernetes

**A Zero Trust Gateway API Pattern for MCP Security**

[![License](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](LICENSE)
[![Kubernetes](https://img.shields.io/badge/Kubernetes-v1.30+-326CE5.svg)](https://kubernetes.io)
[![CNCF](https://img.shields.io/badge/CNCF-Sandbox-green.svg)](https://www.cncf.io/sandbox-projects/)
[![Demo Video](https://img.shields.io/badge/Demo-YouTube-red.svg)](https://youtu.be/yCssWgrNQzg)

A production-reference architecture that secures AI agent traffic on Kubernetes using [kgateway](https://kgateway.dev) (CNCF Sandbox), [agentgateway](https://agentgateway.dev) (Linux Foundation), [Keycloak](https://www.keycloak.org) (CNCF), and [OpenTelemetry](https://opentelemetry.io) (CNCF Graduated).

Deploy the full stack with a single command, run four attack scenarios, and observe everything in Grafana and Jaeger.

---

## Architecture

```
┌─────────────────────────────────────────────────────────┐
│                    Kubernetes Cluster                     │
│                                                          │
│  ┌──────────┐    ┌──────────────────┐    ┌────────────┐ │
│  │ AI Agent │───▶│   agentgateway   │───▶│ MCP Server │ │
│  │ (Client) │    │  (Data Plane)    │    │ (Trusted)  │ │
│  └──────────┘    │                  │    └────────────┘ │
│                  │ • JWT Auth       │    ┌────────────┐ │
│                  │ • RBAC Policy    │───▶│ MCP Server │ │
│                  │ • Tool Poisoning │    │ (Poisoned) │ │
│                  │   Mitigation     │    └────────────┘ │
│                  │ • OTel Tracing   │                    │
│                  └────────┬─────────┘                    │
│  ┌──────────┐            │            ┌──────────────┐  │
│  │ kgateway │◀───────────┘            │  Keycloak    │  │
│  │ (Control │  Gateway API            │  (OIDC/JWT)  │  │
│  │  Plane)  │  CRDs                   └──────────────┘  │
│  └──────────┘                                           │
│                  ┌──────────────────────────────────┐    │
│                  │  Observability Stack             │    │
│                  │  OTel Collector → Jaeger/Grafana │    │
│                  └──────────────────────────────────┘    │
└─────────────────────────────────────────────────────────┘
```

| Component | Project | Role |
|-----------|---------|------|
| **kgateway** | CNCF Sandbox | Kubernetes control plane — manages agentgateway proxies via Gateway API CRDs |
| **agentgateway** | Linux Foundation | MCP-aware data plane — JWT auth, RBAC, tool poisoning mitigation, session management |
| **Keycloak** | CNCF | OIDC provider — agent realm, client credentials, short-TTL tokens, role-based identity |
| **OpenTelemetry** | CNCF Graduated | Distributed tracing and metrics collection for MCP sessions |
| **Jaeger + Grafana** | CNCF | Trace visualization and security dashboards |

---

## What You Get

- **Per-session JWT authentication** — Every MCP session requires a valid token from Keycloak with audience and scope validation
- **Tool-level RBAC** — Agents can only invoke tools explicitly allowed for their role; unknown tools are denied by default
- **Tool poisoning mitigation** — RBAC allowlist prevents poisoned tool descriptions from being executed, regardless of hidden prompt injections
- **Per-request authentication** — Every MCP request is validated via JWKS signature verification; stolen session IDs alone don't grant access
- **Full observability** — Every MCP tool call traced end-to-end in Jaeger, with security metrics in Grafana dashboards
- **OWASP Agentic AI Top 10 coverage** — Four reproducible attack/defense scenarios mapped to real threat categories

---

## Quick Start

### Prerequisites

```bash
kubectl >= 1.30
helm    >= 3.14
k3d     >= 5.7    # optional — only needed if you don't have a cluster
docker  >= 24     # optional — only needed for k3d
node    >= 18     # for MCP test servers
curl, jq
```

> **Existing cluster?** If `kubectl cluster-info` succeeds, the k3d step is automatically skipped.
> Each component is checked independently — only missing pieces are installed.

### Deploy

```bash
# 1. Clone the repository
git clone https://github.com/graphsentinel/securing-ai-agents-on-kubernetes.git
cd securing-ai-agents-on-kubernetes

# 2. Deploy the full stack (idempotent — skips already-running components)
make deploy

# 3. Verify all components are running
make health

# 4. Run all four attack scenarios
make scenarios

# 5. Open Grafana and Jaeger dashboards
make port-forward
# Grafana:  http://localhost:3000 (admin/demo)
# Jaeger:   http://localhost:16686
# Keycloak: http://localhost:8080 (admin/demo)
```

### Deploy individual components

```bash
make deploy-cluster        # k3d cluster (skipped if kubectl has a context)
make deploy-gateway        # kgateway + agentgateway
make deploy-keycloak       # Keycloak OIDC provider
make deploy-observability  # OTel + Jaeger + Grafana
make deploy-mcp-servers    # MCP test servers
```

---

## Attack Scenarios

Four reproducible attack/defense scenarios demonstrate the security controls in action.

| # | Scenario | OWASP Risk | Attack | Expected Result |
|---|----------|-----------|--------|-----------------|
| 1 | **RBAC Bypass** | A02: Broken Access Control | `read-agent` attempts to call `get-env` (forbidden tool) | `Unknown tool` — tool filtered by CEL RBAC |
| 2 | **Tool Poisoning** | A01: Prompt Injection | Poisoned tool name (`calculate_sum`) with hidden instructions | Tool blocked by RBAC allowlist — not in allowlist |
| 3 | **Authentication Bypass** | A07: Identification and Authentication Failures | No token, tampered token, stolen session without token | `401 Unauthorized` — JWT validation enforced on every request |
| 4 | **Cascading Failure** | A06 + A02 + A07: Defense-in-Depth | Chain RBAC bypass + auth bypass + token tamper + session forge | All 4 layers blocked — no cascading compromise |

### Run individually

```bash
make scenario-1    # RBAC bypass attempt
make scenario-2    # Tool poisoning attack
make scenario-3    # Authentication bypass (token theft & tampering)
make scenario-4    # Cascading failure (multi-layer attack chain)
```

Each scenario prints a clear PASS/FAIL result and can be used in CI pipelines via `make validate`.

---

## Customization

> **Configuration source of truth**: All active gateway behavior is defined in `deploy/manifests/gateway-api.yaml` via AgentgatewayPolicy CRDs. The files in `config/agentgateway/` are reference documentation only — editing them does not change runtime behavior.

### Add your own MCP server

1. Deploy the server manifest in `deploy/manifests/`
2. Add the backend target in `deploy/manifests/gateway-api.yaml` (AgentgatewayBackend resource)
3. Update the CEL RBAC expression to allow the new tools

```yaml
# In deploy/manifests/gateway-api.yaml — AgentgatewayBackend
spec:
  mcp:
    targets:
      - name: my-mcp-server
        static:
          host: my-mcp-server.default.svc.cluster.local
          port: 3001
          protocol: StreamableHTTP
```

See [examples/custom-mcp-server/](examples/custom-mcp-server/) for a complete walkthrough.

### Use a different OIDC provider

Replace Keycloak with Auth0, Okta, or any OIDC-compliant provider by updating the JWT auth policy in `deploy/manifests/gateway-api.yaml`:

```yaml
# In deploy/manifests/gateway-api.yaml — AgentgatewayPolicy (mcp-jwt-auth)
traffic:
  jwtAuthentication:
    providers:
      - issuer: "https://your-provider.com/"
        audiences: ["agentgateway"]
        jwks:
          remote:
            jwksPath: ".well-known/jwks.json"
```

See [examples/custom-oidc-provider/](examples/custom-oidc-provider/) for provider-specific guides.

### Define custom RBAC policies

Update the CEL expressions in `deploy/manifests/gateway-api.yaml` (mcp-tool-rbac policy):

```yaml
# In deploy/manifests/gateway-api.yaml — AgentgatewayPolicy (mcp-tool-rbac)
backend:
  mcp:
    authorization:
      action: Deny
      policy:
        matchExpressions:
          - "jwt.azp == 'data-analyst' && !(mcp.tool.name in ['query_database', 'export_csv'])"
```

See [examples/custom-rbac-policies/](examples/custom-rbac-policies/) for common patterns.

---

## Observability

### Grafana Dashboard

The included dashboard (`config/grafana/dashboard.json`) provides:

| Panel | Metric | Shows |
|-------|--------|-------|
| MCP Sessions Active | `agentgateway_mcp_sessions_active` | Number of active MCP sessions |
| Tool Calls by Role | `agentgateway_tool_calls_total{role}` | Tool invocations per agent role |
| Auth Failures | `agentgateway_auth_failures_total` | 401/403 error count |
| Tool Blocked | `agentgateway_tool_blocked_total` | Suspicious tools blocked by RBAC |
| Session Duration | `agentgateway_session_duration_seconds` | Session lifetime histogram |
| Token TTL | `keycloak_token_ttl_remaining` | Remaining token lifetime |

### Jaeger Traces

Every MCP tool call produces a full trace:

```
AI Agent Request
  └─ agentgateway: JWT Validation (2ms)
       └─ agentgateway: RBAC Check (1ms)
            └─ agentgateway: Tool Poisoning Scan (3ms)
                 └─ MCP Server: Tool Execution (45ms)
                      └─ agentgateway: Response Filtering (1ms)
                           └─ OTel Export (async)
```

---

## OWASP Agentic AI Top 10 Mapping

| OWASP Risk | Demo Scenario | Defense |
|-----------|---------------|---------|
| A01: Prompt Injection | Tool poisoning via description | RBAC allowlist blocks unknown tools |
| A02: Broken Access Control | read-agent invokes forbidden tool | CEL per-tool RBAC policy |
| A03: Tool Misuse | Unauthorized tool invocation | JWT + per-tool authorization |
| A05: Insufficient Logging | — | OTel tracing + Grafana dashboard |
| A06: Excessive Permissions | Long-lived admin tokens | Keycloak short-TTL + role-specific client credentials |
| A07: Auth Failures | No token / tampered token / stolen session | JWT + JWKS signature validation per request |
| A09: Supply Chain | Poisoned MCP server | RBAC allowlist model |

---

## Project Structure

```
.
├── README.md
├── LICENSE                          # Apache 2.0
├── Makefile                         # make deploy / scenarios / validate / clean / help
├── docs/
│   ├── architecture.md              # Detailed architecture and component interactions
│   ├── threat-model.md              # OWASP Agentic AI Top 10 threat analysis
│   └── security-checklist.md        # Pre-production security checklist
├── deploy/
│   ├── k3d/
│   │   └── cluster-config.yaml      # k3d cluster configuration
│   ├── helm-values/
│   │   ├── agentgateway-values.yaml
│   │   ├── keycloak-values.yaml
│   │   ├── otel-collector-values.yaml
│   │   ├── jaeger-values.yaml
│   │   └── grafana-values.yaml
│   └── manifests/
│       ├── gateway-api.yaml         # Gateway, Backend, Policies (source of truth)
│       └── mcp-servers.yaml         # Trusted + poisoned MCP server manifests
├── config/
│   ├── agentgateway/                # Reference documentation only (not used at runtime)
│   │   ├── config.yaml              # Reference: listeners, routes, backends
│   │   ├── jwt-policy.yaml          # Reference: JWT authentication
│   │   ├── rbac-policy.yaml         # Reference: Tool-level RBAC
│   │   └── telemetry-policy.yaml    # Reference: OTel tracing + metrics
│   ├── keycloak/
│   │   └── mcp-agents-realm.json    # Realm, clients, roles (declarative)
│   ├── otel-collector/
│   │   └── config.yaml              # OTLP receivers, processors, exporters
│   └── grafana/
│       ├── dashboard.json           # Import-ready security dashboard
│       └── datasources.yaml         # Jaeger + Prometheus datasources
├── scenarios/
│   ├── README.md                    # Scenario overview and usage
│   ├── 01-rbac-bypass/
│   │   ├── README.md
│   │   ├── attack.sh
│   │   └── validate.sh
│   ├── 02-tool-poisoning/
│   │   ├── README.md
│   │   ├── poisoned-server/
│   │   │   ├── Dockerfile
│   │   │   ├── server.py
│   │   │   └── requirements.txt
│   │   ├── attack.sh
│   │   └── validate.sh
│   ├── 03-auth-bypass/
│   │   ├── README.md
│   │   ├── attack.sh
│   │   └── validate.sh
│   └── 04-cascading-failure/
│       ├── README.md
│       ├── attack.sh
│       └── validate.sh
├── examples/
│   ├── custom-mcp-server/           # Add your own MCP server
│   ├── custom-oidc-provider/        # Swap Keycloak for Auth0/Okta
│   └── custom-rbac-policies/        # Custom role-tool mappings
└── scripts/
    ├── setup.sh                     # Modular deploy (cluster|gateway|keycloak|observability|all)
    ├── teardown.sh                  # Clean up everything
    ├── get-token.sh                 # Get JWT tokens from Keycloak
    └── health-check.sh              # Verify all components are running
```

---

## License

This project is licensed under the Apache License 2.0. See [LICENSE](LICENSE) for details.

All manifests, policies, and configurations are designed to be reused and extended for your own MCP security infrastructure.

---

**Mustafa Dayioglu** — [mustafa.dayioglu@gmail.com](mailto:mustafa.dayioglu@gmail.com) — [github.com/graphsentinel](https://github.com/graphsentinel)
