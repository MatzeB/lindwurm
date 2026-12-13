The AVX-512 intrinsics that permute lanes of one or two vectors, those of BF16,
and compression and expansion under masks from arguments and comparisons: each
function of evex_permutes.ll against the result llc computes. The assembly is
evex_permutes_asm.mi. Runs where the CPU has AVX-512 with BF16 and VBMI2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/evex_permutes.ll -o permute.s
  $ cg_test.py --check-regalloc ${TESTDIR}/evex_permutes_check.ll -o check.s
  $ cc -w permute.s check.s -o permute
  $ if grep -qw avx512_bf16 /proc/cpuinfo && grep -qw avx512_vbmi2 /proc/cpuinfo; then ./permute; fi
