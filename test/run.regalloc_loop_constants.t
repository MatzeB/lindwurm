Exercise both bit-test masks, the null pointer, the indirect call, loop exits,
and paths bypassing the loop. The checker relies on preserved registers too.

  $ [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null || exit 80
  $ PATH=${TESTDIR}/..:$PATH
  $ cg_test.py -o loop.s ${TESTDIR}/regalloc_loop_constants.ll
  $ cg_test.py -o check.s ${TESTDIR}/regalloc_loop_constants_check.ll
  $ cc -w -o loop loop.s check.s
  $ ./loop
  loop register preservation: OK
