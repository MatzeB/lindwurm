Calls without LLVM memory effects still share the outgoing argument area
when they take arguments on the stack.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/outgoing_unordered.ll -o args.s
  $ cg_test.py ${TESTDIR}/outgoing_unordered_check.ll -o check.s
  $ cc -w args.s check.s -lm -o check
  $ ./check
  $ llc -O3 -relocation-model=pic ${TESTDIR}/outgoing_unordered.ll -o oracle.s
  $ cc -w oracle.s check.s -lm -o oracle
  $ ./oracle
