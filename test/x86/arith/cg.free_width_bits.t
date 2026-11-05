Free-width integer bit operations preserve exact results and observed high bits.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o subject.s ${TESTDIR}/free_width_bits.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/free_width_bits_check.ll &&
  >   cc -w -o check subject.s check.s &&
  >   ./check || echo "$? failed"
  > fi
