Check unsigned 64x64 products selected as MULX against a reference that
multiplies 32-bit limbs: high and low halves, an i128 product, folded and
unfolded factor loads, a load before a store to it, a square and a row of
multiply-accumulate.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw bmi2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o mulx.s ${TESTDIR}/mulx.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/mulx_check.ll &&
  >   cc -w -o check mulx.s check.s &&
  >   ./check || echo "$? failed"
  > fi
