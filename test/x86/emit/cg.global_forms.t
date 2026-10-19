An ifunc resolves at load time, a comdat function's copies collapse to one
with their jump tables, and vectors of addresses and thread-local aliases
are what they name.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/global_forms.ll -o forms.s
  $ cg_test.py ${TESTDIR}/global_forms_check.ll -o check.s
  $ cc -w check.s forms.s -o check
  $ ./check
