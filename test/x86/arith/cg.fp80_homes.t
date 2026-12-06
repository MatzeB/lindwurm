An extended scratch spill uses ten-byte accesses. Exercise both unsigned
conversion paths with a full-width random draw and an exact reference.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/fp80_homes_check.ll -o check.s
  $ cg_test.py --check-regalloc ${TESTDIR}/fp80_homes.ll -o homes.s
  $ cc -w homes.s check.s -o homes
  $ if grep -qw pni /proc/cpuinfo; then ./homes; fi
  $ llc -O3 -relocation-model=pic ${TESTDIR}/fp80_homes.ll -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ if grep -qw pni /proc/cpuinfo; then ./oracle; fi
