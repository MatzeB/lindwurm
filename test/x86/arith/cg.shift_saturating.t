Saturating left shifts of i8 to i128 give the values LLVM's expansion
gives, computed beforehand.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/shift_saturating.ll" -o shift.s
  $ cg_test.py --check-regalloc "${TESTDIR}/shift_saturating_check.ll" -o check.s
  $ cc -w shift.s check.s -o check
  $ ./check
