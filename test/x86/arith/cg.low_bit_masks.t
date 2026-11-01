Check masks of the n low bits selected as BZHI against a reference that
keeps them with i128 arithmetic, for every count up to and including the
width, and beyond it for the guarded and the masked count.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw bmi2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o masks.s ${TESTDIR}/low_bit_masks.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/low_bit_masks_check.ll &&
  >   cc -w -o check masks.s check.s &&
  >   ./check || echo "$? failed"
  > fi
