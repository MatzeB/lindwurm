#!/usr/bin/env bash
set -euo pipefail

make generated
pytest_jobs="${LLPARSE_PYTEST_JOBS:-auto}"

# Run pytest across prysk-collected .t tests.
# Exit code 5 means no tests collected, which is acceptable.
uv run pytest -q -n "${pytest_jobs}" "$@" test/ ir/tests/ || {
    rc=$?
    [ $rc -eq 5 ] || exit $rc
}
