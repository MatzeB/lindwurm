Masks combined from compares of different lane widths (mask_widths_asm.mi),
run against their expected lanes where the CPU has AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/mask_widths.ll -o widths.s
  $ cg_test.py --check-regalloc ${TESTDIR}/mask_widths_check.ll -o check.s
  $ cc -w widths.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo && grep -qw movbe /proc/cpuinfo; then
  >   ./check
  > fi
