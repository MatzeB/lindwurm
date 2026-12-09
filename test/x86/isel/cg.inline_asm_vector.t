Inline assembly with vector operands in XMM and YMM registers: inputs,
outputs, ties, early-clobber struct outputs, named registers and the width
modifiers; run where the CPU has AVX2 and VPCLMULQDQ.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if grep -qw avx2 /proc/cpuinfo && grep -qw vpclmulqdq /proc/cpuinfo; then
  >   cg_test.py --check-regalloc "${TESTDIR}/inline_asm_vector.ll" -o implementation.s &&
  >   cg_test.py "${TESTDIR}/inline_asm_vector_check.ll" -o check.s &&
  >   cc -w implementation.s check.s -o check &&
  >   ./check || echo "$? failed"
  > fi
