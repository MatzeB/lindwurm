Carried invariants and repeated folded reads survive pressure and reentry.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo && grep -qw fma /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o polynomials.s ${TESTDIR}/invariant_polynomials.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/invariant_polynomials_check.ll &&
  >   cc -w -o check polynomials.s check.s &&
  >   ./check || echo "$? failed"
  > fi
