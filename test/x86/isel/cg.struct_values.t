Native check: struct_values_check.ll runs the functions of struct_values.ll,
which copy structs and arrays as whole values, through memory, selects, phis
and calls, and compares what they write, padding included. A failed check puts
its name, and the exit status counts the failures. Each module also links with
the other built by llc, which checks how i128 and vector members pass. The
assembly of the plain functions is struct_values_asm.mi.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py -o check.s ${TESTDIR}/struct_values_check.ll &&
  >   cg_test.py -o module.s ${TESTDIR}/struct_values.ll &&
  >   cc -w -o both check.s module.s &&
  >   { ./both || echo "$? failed"; }
  >   if command -v llc > /dev/null; then
  >     llc -relocation-model=pic -o check_llc.s ${TESTDIR}/struct_values_check.ll &&
  >     llc -relocation-model=pic -o module_llc.s ${TESTDIR}/struct_values.ll &&
  >     cc -w -o callee check_llc.s module.s &&
  >     cc -w -o caller check.s module_llc.s &&
  >     { ./callee || echo "$? failed with llc's checker"; } &&
  >     { ./caller || echo "$? failed with llc's module"; }
  >   fi
  > fi
