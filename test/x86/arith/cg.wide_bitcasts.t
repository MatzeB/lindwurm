I128/vector bitcasts preserve lane order and every bit, including FP payloads.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_bitcasts.ll" > wide.s
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_bitcasts_check.ll" > check.s
  $ cc -w wide.s check.s -o check
  $ ./check
  $ cg_test.py --reparse-after=all "${TESTDIR}/wide_bitcasts.ll" > reparsed.s
  $ cmp wide.s reparsed.s
