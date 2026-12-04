Check the bit patterns through atomic loads and stores of float and double.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/atomic_float.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/atomic_float_check.ll" -o check.s
  $ cc -w implementation.s check.s -o check
  $ ./check
