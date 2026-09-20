#!/usr/bin/env bash
set -euo pipefail

make generated
uv run ruff format
uv run ruff check "$@"
uv run ty check --python .venv
