Halves of words combined into word accesses keep every result, unaligned
words included, and the halves that must stay apart keep theirs.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/combined_halves.ll" -o halves.s
  $ cg_test.py "${TESTDIR}/combined_halves_check.ll" -o check.s
  $ cc -w halves.s check.s -o check
  $ ./check
