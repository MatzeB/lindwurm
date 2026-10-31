Check loads folded into BLSR, BLSI, BLSMSK, TZCNT, LZCNT and POPCNT against
committed answers, including a store after the load that the folded
instruction must not see and a volatile load that stays apart.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw bmi1 /proc/cpuinfo && grep -Eq '\b(abm|lzcnt)\b' /proc/cpuinfo && grep -qw popcnt /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o idioms.s ${TESTDIR}/bit_idiom_loads.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/bit_idiom_loads_check.ll &&
  >   cc -w -o check idioms.s check.s &&
  >   ./check || echo "$? failed"
  > fi
