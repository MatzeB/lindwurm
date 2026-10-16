Exceptions unwinding through our frames (doc/x86_unwind.md): the frames of
unwind_frames.ll keep values in callee-saved registers across a call that
throws, so the unwinder has to restore their caller's from the rows, and
unwind_frames_check.ll checks its own values after catching. It needs a C++
runtime to link with and runs on x86-64 Linux only; until the backend emits
exception tables, clang compiles the catcher. A failed check prints its
name, a lost register usually crashes.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v clang++ > /dev/null; then
  >   cg_test.py -o frames.s ${TESTDIR}/unwind_frames.ll &&
  >   clang++ -w -O2 -c ${TESTDIR}/unwind_frames_check.ll -o check.o 2> /dev/null &&
  >   clang++ -w -o unwind frames.s check.o 2> /dev/null &&
  >   ./unwind
  > fi
