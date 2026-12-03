Check the SSE4.2 string comparisons of pcmpstr_forms.ll against the scalar
reference of pcmpstr_check.ll: 32 immediates covering each element type,
aggregation, polarity and output selection, with explicit and implicit
lengths, register and memory operands; then the same forms with AVX's VEX
encodings.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw sse4_2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o forms.s ${TESTDIR}/pcmpstr_forms.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/pcmpstr_check.ll &&
  >   cc -w -o check forms.s check.s &&
  >   ./check || echo "$? failed"
  > fi
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx /proc/cpuinfo; then
  >   sed 's/"+sse4.2"/"+avx,+sse4.2"/' ${TESTDIR}/pcmpstr_forms.ll > forms_avx.ll &&
  >   cg_test.py --check-regalloc -o forms_avx.s forms_avx.ll &&
  >   grep -q vpcmpestri forms_avx.s &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/pcmpstr_check.ll &&
  >   cc -w -o check_avx forms_avx.s check.s &&
  >   ./check_avx || echo "$? failed"
  > fi

Without SSE4.2 there is no string comparison, as in LLVM.

  $ printf 'declare i32 @llvm.x86.sse42.pcmpistri128(<16 x i8>, <16 x i8>, i8 immarg)\n' > plain.ll
  $ printf 'define i32 @f(<16 x i8> %%a, <16 x i8> %%b) {\n' >> plain.ll
  $ printf '  %%r = call i32 @llvm.x86.sse42.pcmpistri128(<16 x i8> %%a, <16 x i8> %%b, i8 12)\n' >> plain.ll
  $ printf '  ret i32 %%r\n}\n' >> plain.ll
  $ cg_test.py plain.ll 2>&1 | tail -1
  ValueError: llvm.x86.sse42.pcmpistri128 requires the sse4.2 target feature
