Bounded differences use dword gather indices; sparse masked loads keep only
active lanes. Both modules compile through our backend.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/gather_narrow_indices.ll -o gathers.s
  $ cg_test.py --check-regalloc ${TESTDIR}/gather_narrow_indices_check.ll -o check.s
  $ cc -w gathers.s check.s -o check
  $ if rg -q '\bavx2\b' /proc/cpuinfo; then ./check; fi
