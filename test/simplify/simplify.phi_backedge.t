Check the values carried by a back edge through binary and comparison
threading and through simplification of a PHI with a poison input.

  $ PATH=${TESTDIR}/../..:$PATH
  $ if [ "$(uname -m)" = x86_64 ]; then
  >   cg_test.py -o phi.s "${TESTDIR}/simplify.phi_backedge.ll" &&
  >   cg_test.py -o check.s "${TESTDIR}/simplify.phi_backedge_check.ll" &&
  >   cc -w phi.s check.s -o check &&
  >   ./check
  > fi
