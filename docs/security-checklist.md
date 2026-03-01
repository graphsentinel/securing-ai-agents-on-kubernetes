# Security Checklist

Use this checklist before deploying MCP security infrastructure to production.

## Identity & Authentication

- [ ] OIDC provider (Keycloak) uses HTTPS with valid TLS certificate
- [ ] JWT token TTL is ≤ 15 minutes (demo uses 5 min)
- [ ] Client secrets are stored in Kubernetes Secrets (not in config files)
- [ ] Audience claim is validated (`agentgateway`)
- [ ] JWKS endpoint is cached and refresh interval is configured
- [ ] Service account tokens use `client_credentials` grant (not password grant)

## Authorization & RBAC

- [ ] All agent roles have explicit CEL allowlist expressions (no unrestricted roles in production)
- [ ] Default policy is deny-all (unknown tools are blocked)
- [ ] Role-to-tool mappings are reviewed and documented
- [ ] Admin-agent access is restricted to specific, audited operations
- [ ] Tool names follow a consistent naming convention (e.g., `service_action`)

## Session Security

- [ ] Per-request JWT validation is enforced (session IDs alone don't grant access)
- [ ] Session timeout is configured (max lifetime)
- [ ] Concurrent session limit per agent is set
- [ ] Token TTL is short enough to limit stolen token window (≤ 5 min recommended)

## MCP Server Security

- [ ] All MCP servers are deployed in dedicated namespaces
- [ ] Container images are from trusted registries with signature verification
- [ ] MCP servers do not have access to cluster-wide resources
- [ ] Pod security standards (restricted) are applied
- [ ] Resource limits (CPU, memory) are set for all MCP server pods

## Observability

- [ ] OTel tracing is enabled for all MCP tool calls
- [ ] Auth failure metrics are collected and alerted
- [ ] Grafana dashboards are configured with appropriate retention
- [ ] Log aggregation captures agentgateway access logs
- [ ] Alerting rules are defined for: auth failures > threshold, blocked tools, session anomalies

## Network

- [ ] agentgateway is the only entry point for MCP traffic
- [ ] MCP servers are not directly accessible from outside the cluster
- [ ] TLS is enabled for all inter-service communication in production
- [ ] Ingress is configured via Gateway API (not raw NodePort/LoadBalancer)

## Operations

- [ ] Helm values are version-controlled
- [ ] Backup strategy for Keycloak realm configuration
- [ ] Runbook for token rotation and secret rotation
- [ ] Incident response plan for compromised agent tokens
- [ ] Regular review of RBAC policies (quarterly)
