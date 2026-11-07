Equal opposite shifts also fold when GEP-style multiplication supplies the scale.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if [ "$(uname -m)" = x86_64 ]; then
  >   cg_test.py --check-regalloc "${TESTDIR}/scaled_shift_pair.ll" > scaled.s &&
  >   cg_test.py --check-regalloc "${TESTDIR}/scaled_shift_pair_check.ll" > check.s &&
  >   cc -w scaled.s check.s -o check && ./check || echo "$? failed"
  > fi
