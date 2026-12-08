Check widened signed offsets and sign extension after a wrapping sum.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/sign_extended_sums.ll -o sums.s
  $ cg_test.py ${TESTDIR}/sign_extended_sums_check.ll -o check.s
  $ cc -w sums.s check.s -o check
  $ ./check
