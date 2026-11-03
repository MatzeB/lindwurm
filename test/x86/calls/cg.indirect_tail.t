Indirect tail dispatch preserves arguments, callee-save registers, observed
callee stack depth and the load before an aliasing store. Outgoing stack
arguments, notail, disabled tails and frame-local arguments remain calls.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/indirect_tail.ll -o subject.s
  $ cg_test.py --check-regalloc ${TESTDIR}/indirect_tail_check.ll -o check.s
  $ cc -w subject.s check.s -o check
  $ ./check

The tail callee may throw through the removed wrapper. Its caller catches
and checks both the exception value and a callee-saved register.

  $ if [ "$(uname -s)" = Linux ] && command -v clang++ > /dev/null; then
  >   cg_test.py --check-regalloc ${TESTDIR}/indirect_tail_unwind.ll -o unwind.s &&
  >   clang++ -w unwind.s -o unwind && ./unwind
  > fi
