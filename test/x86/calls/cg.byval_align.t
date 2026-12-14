A caller realigns over-aligned byval arguments with both a fixed and a
dynamic stack, preserving the latter across the call.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/byval_align.ll" -o caller.s
  $ cg_test.py --check-regalloc "${TESTDIR}/byval_align_check.ll" -o callee.s
  $ cc -w caller.s callee.s -o check
  $ ./check
