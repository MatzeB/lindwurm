Atomic operations return what memory held and leave what they wrote.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/atomics.ll -o atomics.s
  $ cg_test.py ${TESTDIR}/atomics_check.ll -o check.s
  $ cc -w check.s atomics.s -o check
  $ ./check

The read-modify-writes that are loops of compare-exchanges, for every pair
of edge values.

  $ cg_test.py --check-regalloc ${TESTDIR}/atomic_loops.ll -o loops.s
  $ cg_test.py ${TESTDIR}/atomic_loops_check.ll -o loops_check.s
  $ cc -w loops_check.s loops.s -o loops_check
  $ ./loops_check

Single-bit read-modify-writes as locked bit tests, and the bit test
intrinsics.

  $ cg_test.py --check-regalloc ${TESTDIR}/atomic_bit_tests.ll -o bits.s
  $ cg_test.py ${TESTDIR}/atomic_bit_tests_check.ll -o bits_check.s
  $ cc -w bits_check.s bits.s -o bits_check
  $ ./bits_check

Read-modify-writes whose result is only compared, as the flags of their
LOCK forms.

  $ cg_test.py --check-regalloc ${TESTDIR}/atomic_flag_tests.ll -o flags.s
  $ cg_test.py ${TESTDIR}/atomic_flag_tests_check.ll -o flags_check.s
  $ cc -w flags_check.s flags.s -o flags_check
  $ ./flags_check

Flags of locked instructions read after a call or a join, kept in a byte.

  $ cg_test.py --check-regalloc ${TESTDIR}/atomic_flag_repair.ll -o repair.s
  $ cg_test.py ${TESTDIR}/atomic_flag_repair_check.ll -o repair_check.s
  $ cc -w repair_check.s repair.s -o repair_check
  $ ./repair_check

Read-modify-writes of half and bfloat, computed in float on the bits.

  $ cg_test.py --check-regalloc ${TESTDIR}/atomic_half.ll -o half.s
  $ cg_test.py ${TESTDIR}/atomic_half_check.ll -o half_check.s
  $ cc -w half_check.s half.s -o half_check
  $ ./half_check

Atomic accesses of i128 as CMPXCHG16B, and as aligned vector accesses with
AVX; they run where the CPU has both.

  $ cg_test.py --check-regalloc ${TESTDIR}/atomic_i128.ll -o i128.s
  $ cg_test.py ${TESTDIR}/atomic_i128_check.ll -o i128_check.s
  $ cc -w i128_check.s i128.s -o i128_check
  $ if grep -qw cx16 /proc/cpuinfo && grep -qw avx /proc/cpuinfo; then
  >   ./i128_check
  > fi
