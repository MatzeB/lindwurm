Pool constants read from memory where allocation would recreate them still
compute the right values.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o folds.s ${TESTDIR}/constant_folds.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/constant_folds_check.ll &&
  >   cc -w -o check folds.s check.s &&
  >   ./check || echo "$? failed"
  > fi
