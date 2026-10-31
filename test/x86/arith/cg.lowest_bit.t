Check BLSI and BLSMSK against committed answers: every bit position alone,
with the sign bit, with the bits above it and in pairs, zero and the extreme
values, shared intermediates and flag consumers.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw bmi1 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o idioms.s ${TESTDIR}/lowest_bit.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/lowest_bit_check.ll &&
  >   cc -w -o check idioms.s check.s &&
  >   ./check || echo "$? failed"
  > fi
