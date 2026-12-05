Check inverted comparisons selected through flags, including unordered
floating-point inputs for a branch and a select.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/inverted_compare_condition.ll" -o flags.s
  $ cg_test.py "${TESTDIR}/inverted_compare_condition_check.ll" -o check.s
  $ cc -w flags.s check.s -o check
  $ ./check
  $ llc -O3 -relocation-model=pic "${TESTDIR}/inverted_compare_condition.ll" -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ ./oracle
