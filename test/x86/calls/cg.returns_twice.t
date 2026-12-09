Calls that return twice (doc/returns_twice.md): setjmp and longjmp across
calls, values and stack slots live across the second return, a vfork child
that leaves through _exit, nested setjmp, sigsetjmp, and __builtin_setjmp
with dynamic allocations, an ordinary call with stack arguments after a
setjmp in a function with a dynamic stack, a __builtin_setjmp without a
call that could jump, and a nocallback function defined in the module that
jumps (returns_twice.ll). Each function returns, most through
the jump; the checker compares with what it should return.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/returns_twice.ll" > returns_twice.s
  $ cg_test.py "${TESTDIR}/returns_twice_check.ll" > check.s
  $ cc -w returns_twice.s check.s -o check
  $ ./check
