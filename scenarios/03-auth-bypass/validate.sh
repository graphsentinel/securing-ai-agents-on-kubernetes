#!/usr/bin/env bash
# Validate Scenario 3: Authentication Bypass
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
bash "$SCRIPT_DIR/attack.sh" > /dev/null 2>&1
