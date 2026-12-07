An x87 return can cross another call in a private ten-byte spill and be
read twice. A raw bit reader still uses the register representation.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/fp80_call_homes_check.ll -o check.s
  $ cg_test.py --check-regalloc ${TESTDIR}/fp80_call_homes.ll -o homes.s
  $ cc -w homes.s check.s -o homes
  $ ./homes
  $ llc -O3 -relocation-model=pic ${TESTDIR}/fp80_call_homes.ll -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ ./oracle
