The mask-zero boundary is defined, including x with nonzero low input bits.
The invalid wide-count functions are capture-only negative cases.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/narrow_masked_shift_guard.ll" -o tested.s
  $ cg_test.py --check-regalloc "${TESTDIR}/narrow_masked_shift_guard_check.ll" -o checker.s
  $ cc -w tested.s checker.s -o checker
  $ ./checker
