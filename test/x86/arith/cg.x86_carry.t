  $ PATH=${TESTDIR}/../../..:$PATH
  $ llvm-as ${TESTDIR}/x86_carry.ll -o /dev/null
  $ llvm-as ${TESTDIR}/x86_carry_check.ll -o /dev/null
  $ cg_test.py --check-regalloc ${TESTDIR}/x86_carry.ll -o carry.s
  $ cg_test.py --check-regalloc ${TESTDIR}/x86_carry_check.ll -o check.s
  $ cc -w carry.s check.s -o carry
  $ llc -O3 -relocation-model=pic ${TESTDIR}/x86_carry.ll -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ ./carry
  $ ./oracle
