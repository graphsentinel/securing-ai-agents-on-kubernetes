# Architecture

## Overview

This reference architecture secures AI agent MCP (Model Context Protocol) traffic on Kubernetes using a Zero Trust approach. Unlike traditional HTTP-based security, MCP introduces long-lived, bidirectional sessions where per-request authentication is insufficient.

## Architecture Diagram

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

## Components

### kgateway (Control Plane)

- **Project**: CNCF Sandbox
- **Role**: Manages agentgateway proxy instances via Kubernetes Gateway API CRDs
- **Why**: Provides a standard Kubernetes-native control plane for configuring gateway behavior declaratively

### agentgateway (Data Plane)

- **Project**: Linux Foundation
- **Role**: MCP-aware enforcement layer that sits between AI agents and MCP servers
- **Why**: Unlike Envoy or Istio, agentgateway understands the MCP protocol — it can inspect tool names, enforce per-tool authorization, and manage session state
- **Key capabilities**:
  - JWT token validation per MCP request (JWKS signature verification)
  - Tool-level RBAC via CEL expressions (allowlist per role)
  - MCP session management (Streamable HTTP transport)
  - OpenTelemetry trace emission for every tool call

### Keycloak (Identity Provider)

- **Project**: CNCF
- **Role**: OIDC provider for agent identity management
- **Why**: Production-grade identity provider with client_credentials grant for machine-to-machine auth, short-TTL tokens, and declarative realm configuration
- **Configuration**:
  - Realm: `mcp-agents`
  - Clients: `read-agent`, `admin-agent` (service accounts)
  - Roles: `read-agent`, `admin-agent` (mapped to RBAC policies)
  - Token TTL: 300 seconds (5 minutes)

### OpenTelemetry Collector

- **Project**: CNCF Graduated
- **Role**: Receives traces and metrics from agentgateway, forwards to storage backends
- **Pipeline**: OTLP gRPC/HTTP → Batch processor → Jaeger (traces) + Prometheus (metrics)

### Jaeger + Grafana

- **Project**: CNCF
- **Role**: Visualization layer for traces (Jaeger) and metrics (Grafana)
- **Dashboard panels**: Active sessions, tool calls by role, auth failures, blocked tools, session duration, token TTL

## Request Flow

1. AI Agent sends MCP request to agentgateway
2. agentgateway validates JWT token (issuer, audience, signature via JWKS)
3. agentgateway extracts role from token claims
4. agentgateway evaluates CEL deny policy: does the tool match the role's allowlist expression?
5. If allowed, request is forwarded to the target MCP server
6. Response is returned to the agent
7. Trace span is emitted to OTel Collector at each step

## Security Layers

| Layer | Component | What It Checks |
|-------|-----------|---------------|
| Authentication | Keycloak + agentgateway JWT | Valid token, correct issuer, audience match |
| Authorization | agentgateway CEL RBAC | Tool passes CEL deny policy for agent's role |
| Session Security | agentgateway session management | Per-request JWT validation, MCP session lifecycle |
| Observability | OTel + Jaeger + Grafana | Full trace visibility, security metrics |
