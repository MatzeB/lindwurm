Count an unsigned comparison of two limbs with carry instructions, testing
borrow across limbs, equality, the unsigned top bit and counter wraparound.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_compare_count.ll" -o count.s
  $ cg_test.py "${TESTDIR}/wide_compare_count_check.ll" -o check.s
  $ cc -w count.s check.s -o check
  $ ./check
  $ llc -O3 -relocation-model=pic "${TESTDIR}/wide_compare_count.ll" -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ ./oracle
