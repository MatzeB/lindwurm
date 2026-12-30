#!/usr/bin/env bash
set -euo pipefail

make generated
pytest_jobs="${LLPARSE_PYTEST_JOBS:-auto}"

# Run pytest over the prysk .t tests, the .mi tests with a RUN line that
# conftest.py collects, and the Python tests. Arguments go to pytest; test
# paths among them (`test/x86/isel/pass_abs.mi`, `test/foo.t::foo.t`) replace
# the default ones, so that `scripts/test.sh FILE` runs just that file.
paths=(test/ ir/tests/)
# The full run fails unless it ran prysk tests (`--require-prysk`,
# conftest.py), so that collection losing them shows.
if [ $# -eq 0 ]; then
    paths+=(--require-prysk)
fi
for argument in "$@"; do
    if [ -e "${argument%%::*}" ]; then
        paths=()
    elif [[ "$argument" == */* && "$argument" != -* ]]; then
        # pytest-xdist calls this "no tests collected", which passes below.
        echo "scripts/test.sh: no such test: $argument" >&2
        exit 4
    fi
done

# The .t files are bash scripts; pytest-prysk would run them with /bin/sh,
# which is dash on Debian.
PRYSK_SHELL="$(command -v bash)"
export PRYSK_SHELL

# Exit code 5 means no tests collected, which is acceptable.
uv run pytest -q -n "${pytest_jobs}" "$@" "${paths[@]}" || {
    rc=$?
    [ $rc -eq 5 ] || exit $rc
}
