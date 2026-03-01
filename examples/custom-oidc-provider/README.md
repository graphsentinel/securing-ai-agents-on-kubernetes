# Using a Custom OIDC Provider

Replace Keycloak with Auth0, Okta, Azure AD, or any OIDC-compliant provider.

> **Configuration source of truth**: JWT authentication is defined in `deploy/manifests/gateway-api.yaml` via the `mcp-jwt-auth` AgentgatewayPolicy CRD.

## What to Change

### 1. JWT Policy in gateway-api.yaml

Update the JWT authentication policy in `deploy/manifests/gateway-api.yaml` (mcp-jwt-auth AgentgatewayPolicy):

#### Auth0
```yaml
# In spec.traffic.jwtAuthentication.providers:
- issuer: "https://YOUR_DOMAIN.auth0.com/"
  audiences: ["agentgateway"]
  jwks:
    remote:
      backendRef:
        kind: Service
        name: auth0-jwks-proxy
        port: 443
      jwksPath: ".well-known/jwks.json"
```

#### Okta
```yaml
- issuer: "https://YOUR_DOMAIN.okta.com/oauth2/default"
  audiences: ["agentgateway"]
  jwks:
    remote:
      backendRef:
        kind: Service
        name: okta-jwks-proxy
        port: 443
      jwksPath: "oauth2/default/v1/keys"
```

#### Azure AD
```yaml
- issuer: "https://login.microsoftonline.com/YOUR_TENANT_ID/v2.0"
  audiences: ["agentgateway"]
  jwks:
    remote:
      backendRef:
        kind: Service
        name: azure-jwks-proxy
        port: 443
      jwksPath: "YOUR_TENANT_ID/discovery/v2.0/keys"
```

> **Note**: External OIDC providers require a Kubernetes Service that proxies JWKS requests, since the `backendRef` must point to an in-cluster service.

### 2. Token Retrieval

Update `scripts/get-token.sh` to match your provider's token endpoint:

```bash
# Auth0 example
TOKEN=$(curl -sf -X POST \
  "https://YOUR_DOMAIN.auth0.com/oauth/token" \
  -H "Content-Type: application/json" \
  -d '{
    "client_id": "YOUR_CLIENT_ID",
    "client_secret": "YOUR_CLIENT_SECRET",
    "audience": "agentgateway",
    "grant_type": "client_credentials"
  }' | jq -r '.access_token')
```

### 3. Role Claims

The CEL RBAC policy uses `jwt.azp` (authorized party) by default to identify the agent. If your provider uses a different claim for agent identity, update the CEL expressions in `deploy/manifests/gateway-api.yaml` accordingly.

### 4. Skip Keycloak Deployment

```bash
# Deploy without Keycloak
make deploy-cluster
make deploy-gateway
make deploy-observability
make deploy-mcp-servers
# Configure your external OIDC provider manually
```
