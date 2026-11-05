Floating-point constants selected or stored as integer immediates, and the
stores of bitcast sources, keep every bit, and the selects and stores that
stay floating-point keep theirs.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/float_bits.ll" -o bits.s
  $ cg_test.py "${TESTDIR}/float_bits_check.ll" -o check.s
  $ cc -w bits.s check.s -o check
  $ ./check
