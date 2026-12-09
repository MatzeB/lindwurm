A result from RDRAND carries the instruction's success bit.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/rdrand.ll -o random.s
  $ grep -c -w 'rdrand[wlq]' random.s
  3
  $ if grep -qw rdrand /proc/cpuinfo; then
  >   cc -w random.s -o random && ./random
  > fi
