Intrinsics on integers of 65 to 1000 bits expanded into i64 limbs: every case
of wide_intrinsics.ll, generated with its expected results by
gen_wide_limbs.py. llc has no code for funnel shifts by a variable of most
widths above 128 bits.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py "${TESTDIR}/wide_intrinsics_check.ll" > check.s
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_intrinsics.ll" > wide.s
  $ cc -w wide.s check.s -o check
  $ ./check
