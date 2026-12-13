Multiply returns the low four limbs, including carries across partial
products. Switch cases compare the high bits even when low limbs match.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ input="${TESTDIR}/scalar_wide_gaps.ll"
  $ cg_test.py --check-regalloc "$input" -o actual.s
  $ llc -O3 "$input" -o llvm.s
  $ cg_test.py "${TESTDIR}/scalar_wide_gaps_check.ll" -o check.s
  $ for code in actual llvm; do
  >   cc -w "$code.s" check.s -o "$code" && "./$code" || exit 1
  > done
