Constant broadcasts and folded vector operands read the original bits.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/constant_broadcasts.ll" -o tested.s
  $ cg_test.py --check-regalloc "${TESTDIR}/constant_broadcast_registers.ll" -o registers.s
  $ cc -w -c registers.s -o registers.o
  $ cg_test.py "${TESTDIR}/constant_broadcasts_check.ll" -o checker.s
  $ cc -w tested.s checker.s -o check
  $ if grep -qw avx512f /proc/cpuinfo; then ./check || echo "$? failed"; fi
