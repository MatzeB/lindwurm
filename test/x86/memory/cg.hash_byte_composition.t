  $ export PATH="$TESTDIR/../../..:$PATH"
  $ cg_test.py "$TESTDIR/hash_byte_composition.ll" -o fields.s
  $ cg_test.py "$TESTDIR/hash_byte_composition_check.ll" -o check.s
  $ cc -w fields.s check.s -o check
  $ ./check
