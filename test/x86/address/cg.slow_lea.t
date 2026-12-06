The split preserves wrapping arithmetic in both destination widths.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/slow_lea.ll" -o actual.s
  $ cg_test.py "${TESTDIR}/slow_lea_check.ll" -o check.s
  $ llc -O3 "${TESTDIR}/slow_lea.ll" -o oracle.s
  $ cc -w actual.s check.s -o actual
  $ cc -w oracle.s check.s -o oracle
  $ ./actual && ./oracle
