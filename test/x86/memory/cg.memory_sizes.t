memcpy, memmove and memset of constant sizes expand with byte splats and
32-byte vectors where the CPU has them (memory_ops_asm.mi); run them
against the C library. The x86-64-v3 functions run where the CPU has AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/memory_sizes.ll -o sizes.s
  $ cg_test.py --check-regalloc ${TESTDIR}/memory_check.ll -o check.s
  $ cc -w sizes.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo && grep -qw movbe /proc/cpuinfo; then
  >   ./check v3
  > else
  >   ./check
  > fi

The same functions for x86-64-v4, with a 512-bit store to the destination on
a path not taken: the accesses have 64 bytes then (wide_memops_asm.mi).

  $ sed -e 's/"x86-64-v3"/"x86-64-v4" "min-legal-vector-width"="512"/' \
  >   -e 's/^  ret void$/  %null = icmp eq ptr %d, null\n  br i1 %null, label %wide, label %end\nwide:\n  store <16 x i32> zeroinitializer, ptr %d, align 4\n  br label %end\nend:\n  ret void/' \
  >   ${TESTDIR}/memory_sizes.ll > sizes4.ll
  $ cg_test.py --check-regalloc sizes4.ll -o sizes4.s
  $ sed -n '/^memcpy_v3_128:/,/retq/p' sizes4.s | grep -c 'vmovups.*(%rsi), %zmm'
  2
  $ cc -w sizes4.s check.s -o check4
  $ if grep -qw avx512bw /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then
  >   ./check4 v3
  > fi
