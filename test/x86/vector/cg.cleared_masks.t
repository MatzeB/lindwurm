Masks of a classification or a compare whose bits are partly cleared, for 4, 8
and 16 lanes, against llc's code.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx512bw /proc/cpuinfo && grep -qw avx512dq /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/cleared_masks_check.ll
  >   sed 's/@t_/@o_/' ${TESTDIR}/cleared_masks.ll > oracle.ll
  >   llc -O3 -relocation-model=pic oracle.ll -o oracle.s
  >   for tuning in '"tune-cpu"="generic"' '"tune-cpu"="znver4"' '"prefer-vector-width"="256"'; do
  >     sed "s/^attributes #0 = { nounwind/& $tuning/" ${TESTDIR}/cleared_masks.ll > masks.ll
  >     cg_test.py --check-regalloc -o masks.s masks.ll &&
  >     cc -w masks.s oracle.s check.s -o check && ./check || echo "$tuning: $? failed"
  >   done
  > fi
