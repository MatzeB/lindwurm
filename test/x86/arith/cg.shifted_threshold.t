An unsigned aligned threshold can discard low bits without moving the
boundary. Check both sides, the exact threshold and a large unsigned input.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/shifted_threshold.ll" -o threshold.s
  $ cg_test.py "${TESTDIR}/shifted_threshold_check.ll" -o check.s
  $ cc -w threshold.s check.s -o check
  $ ./check
  $ llc -O3 -relocation-model=pic "${TESTDIR}/shifted_threshold.ll" -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ ./oracle
