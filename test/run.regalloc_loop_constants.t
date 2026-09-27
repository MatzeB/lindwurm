Exercise both bit-test masks, the null pointer, the indirect call, loop exits,
and paths bypassing the loop. The C caller also relies on preserved registers.

  $ [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null || exit 80
  $ PATH=${TESTDIR}/..:$PATH
  $ cg_test.py -o loop.s ${TESTDIR}/regalloc_loop_constants.ll
  $ cc -O2 -no-pie -o loop loop.s ${TESTDIR}/regalloc_loop_constants.c
  $ ./loop
  loop register preservation: OK
