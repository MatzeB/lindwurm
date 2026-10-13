#!/usr/bin/env bash
set -euo pipefail

make generated
pytest_jobs="${LLPARSE_PYTEST_JOBS:-auto}"

# Run pytest over the prysk .t tests, the .mi tests with a RUN line that
# conftest.py collects, and the Python tests. Arguments go to pytest; test
# paths among them (`test/x86/isel/pass_abs.mi`, `test/foo.t::foo.t`) replace
# the default ones, so that `scripts/test.sh FILE` runs just that file.
paths=(test/ ir/tests/)
for argument in "$@"; do
    if [ -e "${argument%%::*}" ]; then
        paths=()
        break
    fi
done

# Exit code 5 means no tests collected, which is acceptable.
uv run pytest -q -n "${pytest_jobs}" "$@" "${paths[@]}" || {
    rc=$?
    [ $rc -eq 5 ] || exit $rc
}
