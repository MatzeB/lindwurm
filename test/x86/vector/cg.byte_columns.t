Run the byte columns and check every result byte, including the column
stored before the shared OR.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/byte_columns.ll -o subject.s
  $ cg_test.py --check-regalloc ${TESTDIR}/byte_columns_check.ll -o check.s
  $ cc -w subject.s check.s -o check
  $ if grep -qw sse4_1 /proc/cpuinfo; then ./check; fi

The extra reader of the discarded source leaves the shuffle intact.

  $ sed -n '/^drop_shared:/,/retq/p' subject.s | grep -c pshufb
  1
