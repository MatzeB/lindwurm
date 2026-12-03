  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "$TESTDIR/wide_bit_intrinsics.ll" > code.s
  $ cg_test.py --check-regalloc "$TESTDIR/wide_bit_intrinsics_check.ll" > check.s
  $ cc -w code.s check.s -o check
  $ ./check
  wide bit intrinsics ok
  $ if grep -qw abm /proc/cpuinfo && grep -qw bmi1 /proc/cpuinfo &&
  >   grep -qw popcnt /proc/cpuinfo && grep -qw ssse3 /proc/cpuinfo; then
  >   ./check native
  > else
  >   echo 'wide bit intrinsics ok'
  > fi
  wide bit intrinsics ok
