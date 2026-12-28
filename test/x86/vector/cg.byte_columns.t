Run the byte columns and check every result byte, including the column
stored before the shared OR.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/byte_columns.ll -o subject.s
  $ cg_test.py --check-regalloc ${TESTDIR}/byte_columns_check.ll -o check.s
  $ cc -w subject.s check.s -o check
  $ if grep -qw sse4_1 /proc/cpuinfo; then ./check; fi
