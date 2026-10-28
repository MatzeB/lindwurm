A paired divide keeps ordinary memory effects between its two results.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/divrem_memory_check.ll -o check.s
  $ cg_test.py --check-regalloc --reparse-after=x86_select_instructions ${TESTDIR}/divrem_memory.ll -o pair.s
  $ cc -w pair.s check.s -o check
  $ ./check
  $ cg_test.py --serial-state --check-regalloc ${TESTDIR}/divrem_memory.ll -o serial.s
  $ cc -w serial.s check.s -o serial
  $ ./serial
  $ llc -O3 -relocation-model=pic ${TESTDIR}/divrem_memory.ll -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ ./oracle
