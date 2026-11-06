  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/demanded_poison_flags.ll" -o remainders.s
  $ cg_test.py "${TESTDIR}/demanded_poison_flags_check.ll" -o check.s
  $ cc -w remainders.s check.s -o check
  $ ./check
