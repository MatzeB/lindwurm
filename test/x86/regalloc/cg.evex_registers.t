Loop invariants in xmm16 to xmm31 under AVX-512 (x86/evex.py), checked
against a reference without AVX-512, on CPUs with AVX-512VL. @clobber
overwrites xmm16 to xmm31 between the steps of poly_call.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx512vl /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o registers.s ${TESTDIR}/evex_registers.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/evex_registers_check.ll &&
  >   cc -w -o check registers.s check.s -lm &&
  >   ./check || echo "$? failed"
  > fi
