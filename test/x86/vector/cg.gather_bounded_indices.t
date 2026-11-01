Bounded gather indices retain signed addressing and unrestricted unsigned lanes.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/gather_bounded_indices.ll -o gather.s
  $ cg_test.py --check-regalloc ${TESTDIR}/gather_bounded_indices_check.ll -o check.s
  $ cc -w gather.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo; then ./check; fi
