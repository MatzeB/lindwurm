Native check: nested_aggregates_check.ll calls the functions of
nested_aggregates.ll, whose arguments and results are structs with structs
and arrays in them, and checks each scalar. A failed check puts its name, and
the exit status counts the failures. Each module also links with the other
built by llc, which checks the ABI against LLVM's. The assembly is
nested_aggregates_asm.mi; the check runs on x86-64 Linux.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py -o check.s ${TESTDIR}/nested_aggregates_check.ll &&
  >   cg_test.py -o module.s ${TESTDIR}/nested_aggregates.ll &&
  >   cc -w -o both check.s module.s &&
  >   { ./both || echo "$? failed"; }
  >   if command -v llc > /dev/null; then
  >     llc -relocation-model=pic -o check_llc.s ${TESTDIR}/nested_aggregates_check.ll &&
  >     llc -relocation-model=pic -o module_llc.s ${TESTDIR}/nested_aggregates.ll &&
  >     cc -w -o callee check_llc.s module.s &&
  >     cc -w -o caller check.s module_llc.s &&
  >     { ./callee || echo "$? failed with llc's checker"; } &&
  >     { ./caller || echo "$? failed with llc's module"; }
  >   fi
  > fi
