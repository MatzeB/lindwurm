Binary and tree searches whose probe compares a loaded key for several
users: the key is compared in memory once, and lower_bound's next bounds
are computed on the side of the branch that needs them.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/search_probes.ll -o probes.s || exit 1
  $ cg_test.py ${TESTDIR}/search_probes_check.ll -o check.s || exit 1
  $ cc -w check.s probes.s -o check || exit 1
  $ ./check || exit 1
