Interleaved CMOV groups must preserve the dependency through a different
condition, including on both sides of the shared condition.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/cmov_interleaved.ll -o interleaved.s
  $ cg_test.py ${TESTDIR}/cmov_interleaved_check.ll -o check.s
  $ cc -w interleaved.s check.s -o check
  $ ./check
