llvm.{u,s}{add,sub,mul}.with.overflow of widths that no x86 instruction
reports the overflow of in its flags, such as the i4 multiplication clang
makes of a switch on a narrow field under ThinLTO, against 64-bit arithmetic:
every pair of values of the widths up to 8 bits, edge values of the others.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/narrow_overflow.ll" > overflow.s
  $ cg_test.py --check-regalloc "${TESTDIR}/narrow_overflow_check.ll" > check.s
  $ cc -w overflow.s check.s -o check
  $ ./check || echo "$? failed"
