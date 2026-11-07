Large constant low-bit masks retain exact values and load widths.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw bmi2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc "${TESTDIR}/constant_low_bit_masks.ll" > masks.s &&
  >   cg_test.py --check-regalloc "${TESTDIR}/constant_low_bit_masks_check.ll" > check.s &&
  >   cc -w masks.s check.s -o check && ./check || echo "$? failed"
  > fi
