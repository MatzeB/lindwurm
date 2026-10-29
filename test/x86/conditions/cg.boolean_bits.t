Booleans with defined but arbitrary bits above bit 0, from truncations,
i1 arguments and results, high bytes and mask lanes, read by extensions,
branches, selects, stores, calls, mask tests and byte logic, on every low
byte.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/boolean_bits.ll -o subject.s
  $ cg_test.py ${TESTDIR}/boolean_bits_check.ll -o check.s
  $ cc -w subject.s check.s -o check
  $ ./check
