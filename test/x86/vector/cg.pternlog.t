The ternary logic intrinsics need AVX-512F and VL, as LLVM's patterns do,
and 512-bit vectors are YMM pieces at most, which a target intrinsic cannot
be. pternlog_asm.mi checks what is selected.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ ternlog() {
  >   printf 'define void @f(ptr %%r, ptr %%p) #0 {\n' > "$1.ll"
  >   printf '  %%a = load <%s x i32>, ptr %%p\n' "$2" >> "$1.ll"
  >   printf '  %%m = call <%s x i32> @%s(<%s x i32> %%a, <%s x i32> %%a, <%s x i32> %%a, i32 1)\n' "$2" "$1" "$2" "$2" "$2" >> "$1.ll"
  >   printf '  store <%s x i32> %%m, ptr %%r\n  ret void\n}\n' "$2" >> "$1.ll"
  >   printf 'declare <%s x i32> @%s(<%s x i32>, <%s x i32>, <%s x i32>, i32)\n' "$2" "$1" "$2" "$2" "$2" >> "$1.ll"
  >   printf 'attributes #0 = { "target-features"="%s" }\n' "$3" >> "$1.ll"
  >   cg_test.py "$1.ll" 2>&1 | tail -1
  > }
  $ ternlog llvm.x86.avx512.pternlog.d.128 4 +avx512f
  ValueError: llvm.x86.avx512.pternlog.d.128 requires the avx512f and avx512vl target features
  $ ternlog llvm.x86.avx512.pternlog.d.512 16 +avx512f,+avx512vl
  ValueError: Target intrinsic llvm.x86.avx512.pternlog.d.512 takes illegal type <16 x i32>
