Stored values preserve exact bytes across aliases and independent row pointers.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if grep -qw avx2 /proc/cpuinfo && grep -qw fma /proc/cpuinfo; then
  >   cg_test.py --check-regalloc ${TESTDIR}/store_forward.ll -o subject.s
  >   cg_test.py --check-regalloc ${TESTDIR}/store_forward_check.ll -o oracle.s
  >   cc -w subject.s oracle.s -o check
  >   ./check
  > fi
