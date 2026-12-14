EVEX intrinsics with a mask, an immediate or a rounding, the classes of lanes,
and the shifts and word products that only AVX-512 has, against llc's code on
random and on special values.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx512bw /proc/cpuinfo && grep -qw avx512dq /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/evex_family_check.ll
  >   sed 's/@t_/@o_/' ${TESTDIR}/evex_family.ll > oracle.ll
  >   llc -O3 -relocation-model=pic oracle.ll -o oracle.s
  >   for tuning in '"tune-cpu"="generic"' '"tune-cpu"="znver4"' '"prefer-vector-width"="256"'; do
  >     sed "s/^attributes #0 = { nounwind/& $tuning/" ${TESTDIR}/evex_family.ll > family.ll
  >     cg_test.py --check-regalloc -o family.s family.ll &&
  >     cc -w family.s oracle.s check.s -o check && ./check || echo "$tuning: $? failed"
  >   done
  > fi
