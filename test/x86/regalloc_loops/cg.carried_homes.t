Loops carrying more positions and velocities than there are XMM registers,
in the shape of n-body's advance() after ThinLTO: the values arrive in the
right registers on the back edge (carried_homes.mi).

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/carried_homes.ll -o homes.s
  $ cg_test.py ${TESTDIR}/carried_homes_check.ll -o check.s
  $ cc -w homes.s check.s -o check
  $ ./check
