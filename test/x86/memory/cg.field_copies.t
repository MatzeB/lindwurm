Two adjacent fields copied as one vector keep every copied byte, unaligned
ones included, and the copies that must stay apart keep theirs, among them
one whose first store writes the second source field.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/field_copies.ll" -o copies.s
  $ cg_test.py "${TESTDIR}/field_copies_check.ll" -o check.s
  $ cc -w copies.s check.s -o check
  $ ./check
