#!/usr/bin/env bash
set -euo pipefail

# prysk defaults to /bin/bash, which does not exist on NixOS.
if [ $# -eq 0 ]; then
    set -- test
fi
exec uv run prysk --shell="$(command -v bash)" "$@"
