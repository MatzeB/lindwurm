Unaligned reconstruction keeps pre-store values and shared observations.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/loaded_bytes.ll -o subject.s
  $ cg_test.py --check-regalloc ${TESTDIR}/loaded_bytes_check.ll -o check.s
  $ cc -w subject.s check.s -o check
  $ ./check
