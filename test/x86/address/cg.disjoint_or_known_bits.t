  $ export PATH="$TESTDIR/../../..:$PATH"
  $ cg_test.py "$TESTDIR/disjoint_or_known_bits.ll" -o disjoint.s
  $ cg_test.py "$TESTDIR/disjoint_or_known_bits_check.ll" -o check.s
  $ cc -w disjoint.s check.s -o check
  $ ./check
