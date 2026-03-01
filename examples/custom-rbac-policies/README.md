# Custom RBAC Policies

Define fine-grained tool access rules for your specific use case.

> **Configuration source of truth**: RBAC is defined in `deploy/manifests/gateway-api.yaml` via the `mcp-tool-rbac` AgentgatewayPolicy CRD using CEL expressions.

## How It Works

The CEL RBAC policy uses a **deny** action with match expressions. If a request matches any expression, the tool is denied. Tools not matched by any deny expression are allowed.

```yaml
# In deploy/manifests/gateway-api.yaml — AgentgatewayPolicy (mcp-tool-rbac)
backend:
  mcp:
    authorization:
      action: Deny
      policy:
        matchExpressions:
          - "jwt.azp == 'read-agent' && !(mcp.tool.name in ['echo', 'get-sum', 'get-tiny-image'])"
```

Translation: If the caller is `read-agent` AND the tool is NOT in the allowlist, DENY.

## Common Patterns

### Read-Only Agent
```yaml
matchExpressions:
  - "jwt.azp == 'read-only' && !(mcp.tool.name in ['filesystem_read_file', 'filesystem_list_directory', 'database_query', 'memory_read'])"
```

### Data Analyst
```yaml
matchExpressions:
  - "jwt.azp == 'data-analyst' && !(mcp.tool.name in ['query_database', 'export_csv', 'generate_report', 'read_dashboard'])"
```

### CI/CD Agent
```yaml
matchExpressions:
  - "jwt.azp == 'ci-agent' && !(mcp.tool.name in ['run_tests', 'build_image', 'deploy_staging', 'read_logs'])"
```

### Customer Support Agent
```yaml
matchExpressions:
  - "jwt.azp == 'support-agent' && !(mcp.tool.name in ['lookup_customer', 'read_ticket', 'update_ticket_status', 'send_notification'])"
```

### Multiple roles in one policy
```yaml
matchExpressions:
  - "jwt.azp == 'read-agent' && !(mcp.tool.name in ['echo', 'get-sum'])"
  - "jwt.azp == 'data-analyst' && !(mcp.tool.name in ['query_database', 'export_csv'])"
  - "jwt.azp == 'ci-agent' && !(mcp.tool.name in ['run_tests', 'build_image'])"
```

## Best Practices

1. **Deny by default**: The CEL allowlist pattern ensures unlisted tools are automatically denied.
2. **Principle of least privilege**: Start with the minimum set of tools and add more as needed.
3. **Audit regularly**: Review RBAC policies quarterly. Check Grafana's "Tool Calls by Role" panel for actual usage patterns.
4. **Namespace your tools**: Use prefixes like `database_`, `filesystem_`, `email_` to group related tools and simplify CEL expressions.
5. **Test with `tools/list`**: After updating the policy, verify that `tools/list` only returns the expected tools for each agent role.
