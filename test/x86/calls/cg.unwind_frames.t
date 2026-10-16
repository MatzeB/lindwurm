Exceptions thrown, unwound and caught in code we compile
(doc/x86_unwind.md): the frames of unwind_frames.ll keep values in
callee-saved registers across a call that throws, so the unwinder has to
restore their caller's from the rows, and one runs a cleanup and resumes;
unwind_frames_check.ll catches by type, by a catch-all and by selector,
and checks its own values after each catch. It needs a C++ runtime to link
with and runs on x86-64 Linux only. A failed check prints its name, a lost
register or a missing table usually crashes or terminates.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v clang++ > /dev/null; then
  >   cg_test.py -o frames.s ${TESTDIR}/unwind_frames.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/unwind_frames_check.ll &&
  >   clang++ -w -o unwind frames.s check.s 2> /dev/null &&
  >   ./unwind
  > fi
