# Scenario 4: Cascading Failure (Multi-Layer Attack)

## OWASP Risk
A06: Excessive Permissions + A02: Broken Access Control + A07: Auth Failures

## Description
Chains multiple attack vectors together to prove defense-in-depth:
RBAC bypass + authentication bypass + session theft + token tampering.
Even when combining attack techniques, no single failure cascades into
a broader compromise.

## Attack Flow
1. **RBAC bypass**: read-agent calls forbidden tool `get-env` -> blocked by CEL policy
2. **Auth bypass**: Stolen session ID used without token -> 401 (auth required)
3. **Token + session**: Tampered token with stolen session -> 401 (signature invalid)
4. **Fabricated session**: Valid token with fake session ID -> 400 (invalid session)

## What This Proves
- RBAC blocks vertical escalation: read-agent cannot invoke admin tools
- Authentication blocks unauthenticated access: session IDs are not credentials
- Token validation blocks tampering: corrupted signatures are rejected
- Session validation blocks fabrication: only gateway-issued session IDs are accepted
- No cascading effect: combining multiple attack vectors doesn't bypass any layer

## Difference from Scenarios 1 and 3
Scenario 1 tests RBAC bypass alone. Scenario 3 tests authentication bypass alone.
This scenario chains all attack vectors together to demonstrate that a multi-step
attack is blocked at every layer — proving defense-in-depth.
