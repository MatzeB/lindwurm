Last-active extraction returns the highest selected lane or the fallback.
Check every mask, preserving signed zeros and quiet NaN payload bits.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/last_active.ll -o last.s
  $ cg_test.py --check-regalloc ${TESTDIR}/last_active_check.ll -o check.s
  $ cc -w last.s check.s -o check
  $ ./check
