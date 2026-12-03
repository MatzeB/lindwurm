Both spellings of unknown profile metadata leave switch probabilities unset.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ sed 's/, !"sample-profile"//' "$TESTDIR/switch_unknown_profile.ll" > legacy.ll
  $ sed 's/, !prof !0//; /^!0 =/d' "$TESTDIR/switch_unknown_profile.ll" > unprofiled.ll
  $ cg_test.py "$TESTDIR/switch_unknown_profile.ll" > current.s
  $ cg_test.py legacy.ll > legacy.s
  $ cg_test.py unprofiled.ll > unprofiled.s
  $ cmp current.s legacy.s
  $ cmp current.s unprofiled.s
