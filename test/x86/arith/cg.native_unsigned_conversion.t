Check AVX-512F unsigned scalar conversions against exact result encodings
for high-bit inputs and values rounded in the float or double format.
The caller also preserves both results across a callee that clears their
argument registers.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/native_unsigned_conversion.ll" -o conversions.s
  $ cg_test.py "${TESTDIR}/native_unsigned_conversion_check.ll" -o check.s
  $ cc -w conversions.s check.s -o check
  $ if grep -qw avx512f /proc/cpuinfo; then ./check; fi
  $ llc -O3 -relocation-model=pic "${TESTDIR}/native_unsigned_conversion.ll" -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ if grep -qw avx512f /proc/cpuinfo; then ./oracle; fi
