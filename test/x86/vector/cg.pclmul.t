Check the carry-less multiplications of pclmul.ll against a bit-by-bit
reference over pseudo-random qwords: SSE, AVX and VPCLMULQDQ's YMM form,
each for a CPU that has it, with all four qword selections and folded loads.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ has() { grep -qw "$1" /proc/cpuinfo; }
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && has pclmulqdq; then
  >   cg_test.py --check-regalloc -o pclmul.s ${TESTDIR}/pclmul.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/pclmul_check.ll &&
  >   cc -w -o check pclmul.s check.s &&
  >   { ./check sse || echo "sse: $? failed"; } &&
  >   { ! has avx || ./check avx || echo "avx: $? failed"; } &&
  >   { ! { has avx2 && has vpclmulqdq; } || ./check ymm || echo "ymm: $? failed"; }
  > fi

Without the feature LLVM's patterns require there is no instruction, and
512-bit vectors are YMM pieces at most, which a target intrinsic cannot be.

  $ clmul() {
  >   printf 'define void @f(ptr %%r, ptr %%p) #0 {\n' > "$1.ll"
  >   printf '  %%a = load <%s x i64>, ptr %%p\n' "$2" >> "$1.ll"
  >   printf '  %%m = call <%s x i64> @%s(<%s x i64> %%a, <%s x i64> %%a, i8 0)\n' "$2" "$1" "$2" "$2" >> "$1.ll"
  >   printf '  store <%s x i64> %%m, ptr %%r\n  ret void\n}\n' "$2" >> "$1.ll"
  >   printf 'declare <%s x i64> @%s(<%s x i64>, <%s x i64>, i8)\n' "$2" "$1" "$2" "$2" >> "$1.ll"
  >   printf 'attributes #0 = { "target-features"="%s" }\n' "$3" >> "$1.ll"
  >   cg_test.py "$1.ll" 2>&1 | tail -1
  > }
  $ clmul llvm.x86.pclmulqdq 2 +sse4.2
  ValueError: llvm.x86.pclmulqdq requires the pclmul target feature
  $ clmul llvm.x86.pclmulqdq.256 4 +avx2,+pclmul
  ValueError: llvm.x86.pclmulqdq.256 requires the vpclmulqdq target feature
  $ clmul llvm.x86.pclmulqdq.512 8 +avx512f,+avx512vl,+vpclmulqdq
  ValueError: Target intrinsic llvm.x86.pclmulqdq.512 takes illegal type <8 x i64>
