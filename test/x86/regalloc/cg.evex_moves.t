Allocation's copies, reloads and rematerializations in xmm16 to xmm31
(evex_moves.ll), checked against the same functions without AVX-512, on
CPUs with AVX-512VL.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx512vl /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o moves.s ${TESTDIR}/evex_moves.ll &&
  >   sed -e 's/@\(tie_copy_ymm\|tie_copy_xmm\|tie_zero\|tie_ones\|tie_reload\|edge\)(/@ref_\1(/' -e 's/,+avx512f,+avx512vl,+avx512dq,+avx512bw//' ${TESTDIR}/evex_moves.ll > reference.ll &&
  >   cg_test.py -o reference.s reference.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/evex_moves_check.ll &&
  >   cc -w -o check moves.s reference.s check.s &&
  >   ./check || echo "$? failed"
  > fi
