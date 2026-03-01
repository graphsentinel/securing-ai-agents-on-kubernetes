#!/usr/bin/env bash
# Validate Scenario 1: RBAC Bypass
# Runs the attack and checks the result
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
bash "$SCRIPT_DIR/attack.sh" > /dev/null 2>&1
