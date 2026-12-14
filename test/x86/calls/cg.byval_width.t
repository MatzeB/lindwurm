Byval snapshots, vector-register call arguments, bounded memcpy/memmove and
volatile scalar copies against a byte-pattern oracle and whole-buffer canaries.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc "${TESTDIR}/byval_width.ll" -o tested.s &&
  >   cg_test.py --check-regalloc "${TESTDIR}/byval_width_check.ll" -o checker.s &&
  >   cc -w tested.s checker.s -o checker &&
  >   ./checker || echo "$? failed"
  > fi
