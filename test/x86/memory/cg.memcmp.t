memcmp and bcmp of small constant sizes expand into loads and comparisons
(memcmp_asm.mi); run them against the C library's memcmp. The SSE4.1 and
x86-64-v3 functions run where the CPU has those.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/memcmp_sizes.ll -o sizes.s
  $ cg_test.py --check-regalloc ${TESTDIR}/memcmp_check.ll -o check.s
  $ cc -w sizes.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo && grep -qw movbe /proc/cpuinfo; then
  >   ./check v3
  > elif grep -qw sse4_1 /proc/cpuinfo; then
  >   ./check sse41
  > else
  >   ./check
  > fi
