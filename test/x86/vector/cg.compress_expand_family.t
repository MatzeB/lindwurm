Every AVX-512 compress and expand, and masks from everywhere, against scalar
loops; llc's code runs the same checks. Again with Zen 4's tuning, whose
compressing stores go through a register, and with a preference for 256 bits
that the required width overrides.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx512bw /proc/cpuinfo && grep -qw avx512dq /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo && grep -qw avx512_vbmi2 /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/compress_expand_family_check.ll
  >   llc -O3 -relocation-model=pic ${TESTDIR}/compress_expand_family.ll -o oracle.s
  >   cc -w oracle.s check.s -o oracle && ./oracle || echo "llc: $? failed"
  >   for tuning in '"tune-cpu"="generic"' '"tune-cpu"="znver4"' '"prefer-vector-width"="256"'; do
  >     sed "s/^attributes #0 = { nounwind/& $tuning/" ${TESTDIR}/compress_expand_family.ll > family.ll
  >     cg_test.py --check-regalloc -o family.s family.ll &&
  >     cc -w family.s check.s -o check && ./check || echo "$tuning: $? failed"
  >   done
  > fi
