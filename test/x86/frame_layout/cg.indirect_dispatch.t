A computed-goto loop preserves call order, accumulator, PC and stack state.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/indirect_dispatch.ll -o dispatch.s
  $ cg_test.py --check-regalloc ${TESTDIR}/indirect_dispatch_check.ll -o check.s
  $ cg_test.py --start-before=x86_late_combine --asm=full ${TESTDIR}/round_trip_copies.mi -o copies.s
  $ cc -w dispatch.s copies.s check.s -o check
  $ ./check
