# Scenario 3: Authentication Bypass & Token Theft

## OWASP Risk
A07: Identification and Authentication Failures

## Description
Tests that JWT authentication is enforced on every MCP request. Even if an
attacker steals a valid session ID, they cannot use it without a valid JWT token.
Token tampering (signature corruption) is also detected and rejected.

## What This Proves
- Every request requires a valid JWT token — session IDs alone are not credentials
- Tampered tokens (corrupted signature) are rejected with 401
- Stolen MCP session IDs cannot be used without proper authentication
- Defense-in-depth: authentication + session validation work together

## Steps
1. Establish a valid session with read-agent token -> 200
2. Request without any token -> 401 (authentication required)
3. Request with tampered token (corrupted signature) -> 401
4. Stolen session ID + no token -> 401 (session doesn't bypass auth)
5. Stolen session ID + tampered token -> 401

## Difference from Scenario 1
Scenario 1 tests authorization (RBAC): an authenticated agent trying to access
forbidden tools. This scenario tests authentication: can you bypass token
validation entirely?
