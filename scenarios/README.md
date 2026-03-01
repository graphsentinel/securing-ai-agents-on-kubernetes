# Attack Scenarios

Four reproducible attack/defense scenarios that demonstrate the Zero Trust security controls.

## Prerequisites

- Full stack deployed (`make deploy`)
- All components healthy (`make health`)

## Run All Scenarios

```bash
make scenarios
```

## Individual Scenarios

| # | Scenario | OWASP Risk | Command |
|---|----------|-----------|---------|
| 1 | RBAC Bypass | A02: Broken Access Control | `make scenario-1` |
| 2 | Tool Poisoning | A01: Prompt Injection | `make scenario-2` |
| 3 | Authentication Bypass | A07: Identification and Authentication Failures | `make scenario-3` |
| 4 | Cascading Failure | A06 + A02 + A07: Defense-in-Depth | `make scenario-4` |

## Validation

Run `make validate` to check all scenario results. Returns exit code 0 if all pass.
