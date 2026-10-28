Explicit fp80 accesses preserve all significant bits and touch exactly ten
bytes, even at a protected page boundary. Volatile accesses stay ordered.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc --reparse-after=x86_select_instructions ${TESTDIR}/fp80_memory.ll -o memory.s
  $ cg_test.py ${TESTDIR}/fp80_memory_check.ll -o check.s
  $ cc -w memory.s check.s -o check
  $ ./check
  $ llc -O3 -relocation-model=pic ${TESTDIR}/fp80_memory.ll -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ ./oracle
