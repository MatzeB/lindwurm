Check BLSR/BSR against committed answers, including every bit position,
zero for defined operations, signed inputs, shared values and flag consumers.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw bmi1 /proc/cpuinfo && grep -Eq '\b(abm|lzcnt)\b' /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o idioms.s ${TESTDIR}/bit_idioms.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/bit_idioms_check.ll &&
  >   cc -w -o check idioms.s check.s &&
  >   ./check || echo "$? failed"
  > fi
