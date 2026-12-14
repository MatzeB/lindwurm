Target intrinsics in graphs with operations that have no form at their width
(isel/vector_cuts.py), in a loop too, against llc's code. Some with AVX but
not AVX2, whose code may not hold an instruction of AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx512bw /proc/cpuinfo && grep -qw avx512dq /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo && grep -qw avx512vbmi /proc/cpuinfo && grep -qw gfni /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/vector_cuts_check.ll
  >   sed 's/@t_/@o_/' ${TESTDIR}/vector_cuts.ll > oracle.ll
  >   llc -O3 -relocation-model=pic oracle.ll -o oracle.s
  >   for tuning in '"tune-cpu"="generic"' '"tune-cpu"="znver4"' '"prefer-vector-width"="256"'; do
  >     sed "s/^attributes #0 = { nounwind/& $tuning/" ${TESTDIR}/vector_cuts.ll > cuts.ll
  >     cg_test.py --check-regalloc -o cuts.s cuts.ll &&
  >     cc -w cuts.s oracle.s check.s -o check && ./check || echo "$tuning: $? failed"
  >   done
  > fi
