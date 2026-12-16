Indirect tail calls that pass their target on arrive with every argument,
the static chain and the vector register count (tail_target_asm.mi has the
code).

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/tail_target.ll" -o tested.s
  $ cg_test.py "${TESTDIR}/tail_target_check.ll" -o check.s
  $ cc -w tested.s check.s -o check
  $ ./check
