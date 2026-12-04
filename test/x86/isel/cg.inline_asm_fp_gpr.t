Check bitwise transfers for floating-point general-register operands,
including named outputs and tied inputs.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/inline_asm_fp_gpr.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/inline_asm_fp_gpr_check.ll" -o check.s
  $ cc -w implementation.s check.s -o check
  $ ./check
