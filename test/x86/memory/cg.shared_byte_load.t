  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/shared_byte_load.ll" -o loads.s
  $ cg_test.py "${TESTDIR}/shared_byte_load_check.ll" -o check.s
  $ cc -w loads.s check.s -o check
  $ ./check
