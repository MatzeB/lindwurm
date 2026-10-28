Exceptions unwound through frames whose spill slots are partly 4 bytes
(narrow_unwind.ll): narrow values live across the call that throws, next
to the caller's values in callee-saved registers, which the unwinder
restores from the rows; narrow_landing reloads its narrow values in its
landing pad, and narrow_reads_landing the low halves of 64-bit values,
which it moves as narrow values. narrow_unwind_check.ll catches the
exceptions and checks its own values and the landing pads' sums. It needs a C++ runtime to link with
and runs on x86-64 Linux only.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v clang++ > /dev/null; then
  >   cg_test.py --check-regalloc -o frames.s ${TESTDIR}/narrow_unwind.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/narrow_unwind_check.ll &&
  >   clang++ -w -o unwind frames.s check.s 2> /dev/null &&
  >   ./unwind
  > fi
