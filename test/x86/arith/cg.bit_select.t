Parallel masked inputs preserve bit selection and shared computations.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw bmi1 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc "${TESTDIR}/bit_select.ll" > choose.s &&
  >   cg_test.py --check-regalloc "${TESTDIR}/bit_select_check.ll" > check.s &&
  >   cc -w choose.s check.s -o check && ./check || echo "$? failed"
  > fi
