Under "disable-tail-calls" a call in tail position stays a call, also where
its return would be copied into it, a `notail` call too, and a `musttail`
call still jumps: the callee runs deeper on the stack exactly where the
function calls it.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/disable_tail_calls.ll -o subject.s
  $ cg_test.py ${TESTDIR}/disable_tail_calls_check.ll -o check.s
  $ cc -w subject.s check.s -o check
  $ ./check
