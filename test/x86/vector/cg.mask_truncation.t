Compare masks and sign-extended lanes narrowed by signed packs
(mask_truncation_asm.mi), run against their expected lanes where the CPU
has AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/mask_truncation.ll -o truncation.s
  $ cg_test.py --check-regalloc ${TESTDIR}/mask_truncation_check.ll -o check.s
  $ cc -w truncation.s check.s -o check
  $ if grep -qw avx2 /proc/cpuinfo && grep -qw movbe /proc/cpuinfo; then
  >   ./check
  > fi
