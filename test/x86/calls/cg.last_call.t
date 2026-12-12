Calls that do not return with nothing behind them (doc/x86_isel.md,
"Unreachable"): the unwinder finds the frame of a call that is the last
instruction of its function, of its section or in front of a landing pad,
for a stack walk and for an exception, also when an empty function has the
same address as the one with the call. Without alignment the next function
follows the call directly. It needs a C++ runtime to link with and runs on
x86-64 Linux only, with LLD too if there is one. A failed check prints its
name.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v clang++ > /dev/null; then
  >   cg_test.py -o check.s ${TESTDIR}/last_call_check.ll &&
  >   linkers="default"
  >   if command -v ld.lld > /dev/null; then linkers="default lld"; fi
  >   for options in "" -function-sections --trap-unreachable; do
  >     cg_test.py $options -o aligned.s ${TESTDIR}/last_call.ll &&
  >     sed /p2align/d aligned.s > packed.s &&
  >     for file in aligned packed; do
  >       for linker in $linkers; do
  >         flags=
  >         if [ $linker = lld ]; then flags=-fuse-ld=lld; fi
  >         clang++ -w $flags -o last $file.s check.s 2> /dev/null && ./last ||
  >           echo "failed: $file $linker $options"
  >       done
  >     done
  >   done
  > fi
