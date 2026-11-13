#!/usr/bin/env bash
# Smoke test: runs safe local commands only.
set -euo pipefail
S="$(dirname "$0")/../netops-manager.sh"
"$S" version | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'
"$S" help | grep -q netops-manager
"$S" ifaces >/dev/null
"$S" port 127.0.0.1 1 1 | grep -q PORT
echo "smoke test passed"
