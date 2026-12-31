Masked loads and stores of an odd number of lanes, widened with the added
lanes masked off, keep every lane past the mask off an inaccessible page.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx512bw /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo && grep -qw avx512vbmi /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o masked.s ${TESTDIR}/masked_odd_widths.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/masked_odd_widths_check.ll &&
  >   cc -w masked.s check.s -o check &&
  >   ./check &&
  >   llc -O3 -relocation-model=pic ${TESTDIR}/masked_odd_widths.ll -o oracle.s &&
  >   cc -w oracle.s check.s -o oracle &&
  >   ./oracle || echo "$? failed"
  > fi
