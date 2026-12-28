#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
bash -n "$SCRIPT_DIR/../install.sh"
echo "LXC-RDP Debian 12 installer syntax OK"
