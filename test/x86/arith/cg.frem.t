Native check: frem_check.ll runs the frem functions of frem.ll, which call
fmod and fmodf, scalar and lane by lane, and compares every result with the
exact remainder. A failed check puts the function's name, and the exit
status counts the failures. The assembly is frem_asm.mi; the check runs on
x86-64 Linux.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py -o check.s ${TESTDIR}/frem_check.ll &&
  >   cg_test.py -o frem.s ${TESTDIR}/frem.ll &&
  >   cc -w -o frem frem.s check.s -lm &&
  >   ./frem || echo "$? failed"
  > fi
