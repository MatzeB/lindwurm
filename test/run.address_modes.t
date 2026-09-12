Execute arithmetic at wraparound/displacement boundaries and use the matching
memory operands on real storage. Narrow arithmetic must wrap before entering
a 64-bit address, and both variable indices of a nested GEP must survive.

  $ [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null || exit 80
  $ PATH=${TESTDIR}/..:$PATH
  $ cg_test.py -o addresses.s ${TESTDIR}/address_modes.ll
  $ cc -no-pie -o addresses addresses.s ${TESTDIR}/address_modes.c
  $ ./addresses
  address modes: OK
