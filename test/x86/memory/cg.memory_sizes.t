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
