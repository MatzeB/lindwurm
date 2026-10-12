Fixed allocas remain live across calls, preserve distinct storage and ABI
alignment, and share the existing frame with spills. Lifetime markers emit no
calls and do not require materializing otherwise-unused stack addresses.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py -o alloca.s ${TESTDIR}/isel_alloca.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -o alloca alloca.s ${TESTDIR}/alloca.c && ./alloca
  > fi
