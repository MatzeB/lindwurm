Half and bfloat arguments on the stack arrive, from our caller and from
the compiler's own constants. The assembly is half_stack_arguments_asm.mi.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py -o check.s ${TESTDIR}/half_stack_arguments_check.ll &&
  >   cg_test.py -o half.s ${TESTDIR}/half_stack_arguments.ll &&
  >   cc -w -o half half.s check.s &&
  >   ./half || echo "$? failed"
  > fi
