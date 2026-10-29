Under "no-builtin-memcmp" and "no-builtins" memcmp and bcmp are ordinary
functions: the calls reach the checker's own definitions, which count them,
while a function without the attributes expands memcmp inline.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/no_builtin.ll -o subject.s
  $ cg_test.py ${TESTDIR}/no_builtin_check.ll -o check.s
  $ cc -w subject.s check.s -lm -o check
  $ ./check
