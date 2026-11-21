Tail calls that must not grow the stack (tail_dispatch.ll): a preserve_none
interpreter dispatching through a table, recursions passing stack arguments
in both conventions, byval memory rebuilt or swapped, and variadic
arguments forwarded. Millions of steps overflow an 8 MiB stack unless every
musttail call is a jump; the checker compares the results with the
recurrences'. Six of its values live across calls into preserve_none code,
which changes C's callee-saved registers. The assembly is in
preserve_none_asm.mi and musttail_asm.mi.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/tail_dispatch.ll -o subject.s
  $ cg_test.py --check-regalloc ${TESTDIR}/tail_dispatch_check.ll -o check.s
  $ cc -w subject.s check.s -o check
  $ ulimit -s 8192 && ./check

An exception thrown through preserve_none frames (preserve_none_unwind.ll):
the unwinder restores RBP from their rows, RBX and R12 from the C caller's,
which saves them around the preserve_none call.

  $ if [ "$(uname -s)" = Linux ] && command -v clang++ > /dev/null; then
  >   cg_test.py --check-regalloc ${TESTDIR}/preserve_none_unwind.ll -o unwind.s &&
  >   clang++ -w unwind.s -o unwind && ./unwind
  > fi

What cannot be lowered is refused with the reason, a musttail call never
silently left a call (calling_convention_reject.ll).

  $ for f in x87_result no_target_register other_sret dynamic_stack \
  >     memory_result split_i128 variadic_preserve_none cold_definition \
  >     ghc_call; do
  >   cg_test.py --function=$f ${TESTDIR}/calling_convention_reject.ll \
  >     -o /dev/null 2>&1 | grep -o 'ValueError: .*'
  > done
  ValueError: Unsupported musttail call: the result is returned on the x87 stack
  ValueError: Unsupported musttail call: the arguments leave no register for an indirect target
  ValueError: Unsupported musttail call: the call does not pass on the function's own sret pointer
  ValueError: Unsupported musttail call: stack arguments in a function with a dynamic stack
  ValueError: Unsupported musttail call: the result is returned in memory
  ValueError: Unsupported preserve_none i128 argument split between RAX and the stack
  ValueError: Unsupported variadic preserve_none function
  ValueError: Unsupported calling convention coldcc in a definition
  ValueError: Unsupported calling convention ghccc
