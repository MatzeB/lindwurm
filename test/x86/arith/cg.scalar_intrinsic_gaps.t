Saturating conversions agree with LLVM at the endpoints and for NaNs.
The rounded conversions use the current rounding mode or round ties away.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ input="${TESTDIR}/scalar_intrinsic_gaps.ll"
  $ cg_test.py "$input" -o actual.s
  $ llc -O3 "$input" -o llvm.s
  $ cg_test.py "${TESTDIR}/scalar_intrinsic_gaps_check.ll" -o check.s
  $ grep -q 'cvtss2si' actual.s
  $ grep -q 'vcvtsd2si' actual.s
  $ for code in actual llvm; do
  >   cc -w "$code.s" check.s -lm -o "$code" && "./$code" || exit 1
  > done
