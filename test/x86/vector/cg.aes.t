Check the AES-128 of aes.ll against FIPS-197 Appendix C.1: the key
schedule by AESKEYGENASSIST, encryption, the decryption schedule by AESIMC
and decryption, for SSE, AVX and VAES's two blocks at once, each for a CPU
that has it, with folded round keys.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ has() { grep -qw "$1" /proc/cpuinfo; }
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && has aes; then
  >   cg_test.py --check-regalloc -o aes.s ${TESTDIR}/aes.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/aes_check.ll &&
  >   cc -w -o check aes.s check.s &&
  >   { ./check sse || echo "sse: $? failed"; } &&
  >   { ! has avx || ./check avx || echo "avx: $? failed"; } &&
  >   { ! { has avx2 && has vaes; } || ./check vaes || echo "vaes: $? failed"; }
  > fi

Without the feature LLVM's patterns require there is no instruction, and
512-bit vectors are YMM pieces at most, which a target intrinsic cannot be.

  $ round() {
  >   printf 'define void @f(ptr %%r, ptr %%p) #0 {\n' > "$1.ll"
  >   printf '  %%a = load <%s x i64>, ptr %%p\n' "$2" >> "$1.ll"
  >   printf '  %%m = call <%s x i64> @%s(<%s x i64> %%a, <%s x i64> %%a)\n' "$2" "$1" "$2" "$2" >> "$1.ll"
  >   printf '  store <%s x i64> %%m, ptr %%r\n  ret void\n}\n' "$2" >> "$1.ll"
  >   printf 'declare <%s x i64> @%s(<%s x i64>, <%s x i64>)\n' "$2" "$1" "$2" "$2" >> "$1.ll"
  >   printf 'attributes #0 = { "target-features"="%s" }\n' "$3" >> "$1.ll"
  >   cg_test.py "$1.ll" 2>&1 | tail -1
  > }
  $ round llvm.x86.aesni.aesenc 2 +sse4.2
  ValueError: llvm.x86.aesni.aesenc requires the aes target feature
  $ round llvm.x86.aesni.aesdec.256 4 +aes,+avx2
  ValueError: llvm.x86.aesni.aesdec.256 requires the vaes target feature
  $ round llvm.x86.aesni.aesenc.512 8 +avx512f,+vaes
  ValueError: Target intrinsic llvm.x86.aesni.aesenc.512 takes illegal type <8 x i64>

lddqu is an unaligned load (lddqu_asm.mi), for SSE3 and AVX as in LLVM.

  $ printf 'define <16 x i8> @f(ptr %%p) {\n' > ldu.ll
  $ printf '  %%v = call <16 x i8> @llvm.x86.sse3.ldu.dq(ptr %%p)\n  ret <16 x i8> %%v\n}\n' >> ldu.ll
  $ printf 'declare <16 x i8> @llvm.x86.sse3.ldu.dq(ptr)\n' >> ldu.ll
  $ cg_test.py ldu.ll 2>&1 | tail -1
  ValueError: llvm.x86.sse3.ldu.dq requires the sse3 target feature
