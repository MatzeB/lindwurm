Run the cache, fence, MXCSR and vector-state intrinsics of cache_state.ll on
an AVX2 machine: loads and stores stay on their side of PAUSE, a flush and
the MXCSR accesses, XMM values survive vzeroupper but not vzeroall, a YMM
value does not survive vzeroupper, and the upper halves are clean after
both. The WAITPKG waits run where the CPU has them.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o state.s ${TESTDIR}/cache_state.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/cache_state_check.ll &&
  >   cc -w -o check state.s check.s &&
  >   ./check $(grep -qw waitpkg /proc/cpuinfo && echo waitpkg) || echo "$? failed"
  > fi

Each needs the target feature llc needs.

  $ for call in sse2.lfence sse.sfence avx.vzeroupper avx.vzeroall serialize wbnoinvd; do
  >   printf 'declare void @llvm.x86.%s()\ndefine void @f() "target-features"="-sse,-sse2" {\n  call void @llvm.x86.%s()\n  ret void\n}\n' $call $call > plain.ll
  >   cg_test.py plain.ll 2>&1 | tail -1
  > done
  ValueError: llvm.x86.sse2.lfence requires the sse2 target feature
  ValueError: llvm.x86.sse.sfence requires the sse target feature
  ValueError: llvm.x86.avx.vzeroupper requires the avx target feature
  ValueError: llvm.x86.avx.vzeroall requires the avx target feature
  ValueError: llvm.x86.serialize requires the serialize target feature
  ValueError: llvm.x86.wbnoinvd requires the wbnoinvd target feature
  $ for call in clflushopt clwb cldemote clzero prefetchrs umonitor; do
  >   printf 'declare void @llvm.x86.%s(ptr)\ndefine void @f(ptr %%p) {\n  call void @llvm.x86.%s(ptr %%p)\n  ret void\n}\n' $call $call > plain.ll
  >   cg_test.py plain.ll 2>&1 | tail -1
  > done
  ValueError: llvm.x86.clflushopt requires the clflushopt target feature
  ValueError: llvm.x86.clwb requires the clwb target feature
  ValueError: llvm.x86.cldemote requires the cldemote target feature
  ValueError: llvm.x86.clzero requires the clzero target feature
  ValueError: llvm.x86.prefetchrs requires the movrs target feature
  ValueError: llvm.x86.umonitor requires the waitpkg target feature
  $ printf 'declare void @llvm.x86.sse3.mwait(i32, i32)\ndefine void @f(i32 %%a) {\n  call void @llvm.x86.sse3.mwait(i32 %%a, i32 %%a)\n  ret void\n}\n' > plain.ll
  $ cg_test.py plain.ll 2>&1 | tail -1
  ValueError: llvm.x86.sse3.mwait requires the sse3 target feature
  $ printf 'declare void @llvm.x86.mwaitx(i32, i32, i32)\ndefine void @f(i32 %%a) {\n  call void @llvm.x86.mwaitx(i32 %%a, i32 %%a, i32 %%a)\n  ret void\n}\n' > plain.ll
  $ cg_test.py plain.ll 2>&1 | tail -1
  ValueError: llvm.x86.mwaitx requires the mwaitx target feature
