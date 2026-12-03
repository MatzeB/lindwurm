Calls with stack arguments in functions with a dynamic stack, run: invokes
that return and throw, whose argument areas the stack pointer saved around
them releases on both edges, a musttail call storing into the incoming
slots, and a tail call made an ordinary call (dynamic_stack_calls.ll).
dynamic_stack_calls_check.ll checks the results, the stack pointer after
100000 invokes and the array's contents. It needs a C++ runtime to link
with and runs on x86-64 Linux only.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v clang++ > /dev/null; then
  >   cg_test.py --check-regalloc -o calls.s ${TESTDIR}/dynamic_stack_calls.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/dynamic_stack_calls_check.ll &&
  >   clang++ -w -o check calls.s check.s 2> /dev/null &&
  >   ./check
  > fi
