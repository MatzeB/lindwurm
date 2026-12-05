A void wrapper can tail-jump to a callee that returns an unused scalar in a
general-purpose register. The x87 result, notail marker and actual caller
return value remain ordinary call/return cases.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/tail_discarded_result.ll -o tails.s
  $ cg_test.py ${TESTDIR}/tail_discarded_result_check.ll -o check.s
  $ cc -w tails.s check.s -o check
  $ ./check
  $ llc -O3 -relocation-model=pic ${TESTDIR}/tail_discarded_result.ll -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ ./oracle
