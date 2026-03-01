# Adding a Custom MCP Server

This guide shows how to add your own MCP server to the Zero Trust architecture.

> **Configuration source of truth**: All active gateway behavior is defined in `deploy/manifests/gateway-api.yaml` via AgentgatewayPolicy CRDs.

## Steps

### 1. Create your MCP server manifest

```yaml
# deploy/manifests/my-server.yaml
apiVersion: v1
kind: Pod
metadata:
  name: my-mcp-server
  labels:
    app: my-mcp-server
    role: custom-tools
spec:
  containers:
    - name: mcp-server
      image: your-registry/your-mcp-server:latest
      ports:
        - containerPort: 3001
---
apiVersion: v1
kind: Service
metadata:
  name: my-mcp-server
spec:
  selector:
    app: my-mcp-server
  ports:
    - port: 3001
      targetPort: 3001
```

### 2. Add the backend to gateway-api.yaml

Add your server as a backend target in `deploy/manifests/gateway-api.yaml` (AgentgatewayBackend resource):

```yaml
# In the AgentgatewayBackend spec.mcp.targets section:
apiVersion: agentgateway.dev/v1alpha1
kind: AgentgatewayBackend
metadata:
  name: my-mcp-backend
spec:
  mcp:
    targets:
      - name: my-mcp-server
        static:
          host: my-mcp-server.default.svc.cluster.local
          port: 3001
          protocol: StreamableHTTP
```

### 3. Update RBAC policy

Add your server's tools to the CEL expression in `deploy/manifests/gateway-api.yaml` (mcp-tool-rbac policy):

```yaml
# In the AgentgatewayPolicy (mcp-tool-rbac) matchExpressions:
matchExpressions:
  - "jwt.azp == 'read-agent' && !(mcp.tool.name in ['echo', 'get-sum', 'get-tiny-image', 'my_tool_name', 'my_other_tool'])"
```

### 4. Deploy

```bash
kubectl apply -f deploy/manifests/my-server.yaml
kubectl apply -f deploy/manifests/gateway-api.yaml
```

### 5. Verify

```bash
# Get a token and initialize MCP session
TOKEN=$(scripts/get-token.sh read-agent)

# Initialize session
SESSION=$(curl -s -D /tmp/headers -o /dev/null -X POST http://localhost:3000/mcp \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -d '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"test","version":"1.0"}}}' \
  && grep -i 'mcp-session-id' /tmp/headers | awk '{print $2}' | tr -d '\r')

# Call your tool
curl -s -X POST http://localhost:3000/mcp \
  -H "Authorization: Bearer $TOKEN" \
  -H "Mcp-Session-Id: $SESSION" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -d '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"my_tool_name","arguments":{}}}'
```
