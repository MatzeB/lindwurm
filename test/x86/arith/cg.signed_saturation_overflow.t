llvm.sadd.sat and llvm.ssub.sat of 8, 16, 32 and 64 bits, expanded as the
overflowing instruction and a cmovo of the bound the wrapped result's sign
gives, against the exact result in i128 clamped to the width's range: every
pair of i8 values, edge values of the wider widths.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/signed_saturation_overflow.ll" > saturation.s
  $ cg_test.py --check-regalloc "${TESTDIR}/signed_saturation_overflow_check.ll" > check.s
  $ cc -w saturation.s check.s -o check
  $ ./check || echo "$? failed"
