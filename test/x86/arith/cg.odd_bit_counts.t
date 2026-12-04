Counts on odd scalar widths retain the zero case and original lane width.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/odd_bit_counts.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/odd_bit_counts_check.ll" -o check.s
  $ cc -w implementation.s check.s -o check
  $ ./check
