Check a zero remainder, a nonzero remainder and the loop's final store.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o remainder.s ${TESTDIR}/lsr_tested_remainder.ll &&
  >   cc -w -o remainder remainder.s 2> /dev/null &&
  >   ./remainder
  > fi
