Calls marked tail jump although their callers have allocas, fixed,
dynamic or realigned, also past a lifetime end: the callee's frame then
covers the caller's. A tail call that passes an alloca stays a call.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/tail_marker_frames.ll -o subject.s
  $ grep -E 'jmp.*fill|call.*read_first' subject.s
  \tjmp\tfill@PLT (esc)
  \tjmp\tfill@PLT (esc)
  \tjmp\tfill@PLT (esc)
  \tcallq\tread_first@PLT (esc)
  \tjmp\tfill@PLT (esc)
  \tcallq\tread_first@PLT (esc)
  $ cg_test.py --check-regalloc ${TESTDIR}/tail_marker_frames_check.ll -o check.s
  $ cc -w subject.s check.s -o check
  $ ./check
