Shifted packed windows preserve ordered writes, aliased output and canaries.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc ${TESTDIR}/load_window.ll -o subject.s
  >   cg_test.py --check-regalloc ${TESTDIR}/load_window_check.ll -o check.s
  >   cc -w subject.s check.s -o check
  >   ./check
  > fi
