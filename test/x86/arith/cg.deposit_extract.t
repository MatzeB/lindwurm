Check pdep and pext, as BMI2's PDEP and PEXT and as the expansion without
BMI2, against a bit-by-bit reference: edge masks, pseudo-random operands, a
folded mask load before a store to it and a volatile one.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw bmi2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o deposit.s ${TESTDIR}/deposit_extract.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/deposit_extract_check.ll &&
  >   cc -w -o check deposit.s check.s &&
  >   ./check || echo "$? failed"
  > fi
