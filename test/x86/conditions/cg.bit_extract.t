Bit tests, unrestricted-word equality and carry consumers against a division
oracle with committed powers of two. No reference uses shift-and-mask.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/bit_extract.ll" -o tested.s
  $ cg_test.py --check-regalloc "${TESTDIR}/bit_extract_check.ll" -o checker.s
  $ cc -w tested.s checker.s -o checker
  $ ./checker
