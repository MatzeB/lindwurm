Native check: aggregate_arguments_check.ll calls the functions of
aggregate_arguments.ll with struct and array arguments and results, some
in memory, and defines the functions its callers call, checking what
arrives. A failed check puts its name, and the exit status counts the
failures. Both modules are built by cg_test.py; with llc on the PATH, each
also links with the other built by llc, which checks the ABI against
LLVM's rather than against itself. The assembly is
aggregate_arguments_asm.mi; the check runs on x86-64 Linux.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py -o check.s ${TESTDIR}/aggregate_arguments_check.ll &&
  >   cg_test.py -o module.s ${TESTDIR}/aggregate_arguments.ll &&
  >   cc -w -o both check.s module.s &&
  >   { ./both || echo "$? failed"; }
  >   if command -v llc > /dev/null; then
  >     llc -relocation-model=pic -o check_llc.s ${TESTDIR}/aggregate_arguments_check.ll &&
  >     llc -relocation-model=pic -o module_llc.s ${TESTDIR}/aggregate_arguments.ll &&
  >     cc -w -o callee check_llc.s module.s &&
  >     cc -w -o caller check.s module_llc.s &&
  >     { ./callee || echo "$? failed with llc's checker"; } &&
  >     { ./caller || echo "$? failed with llc's module"; }
  >   fi
  > fi
