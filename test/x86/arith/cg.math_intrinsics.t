Native check: math_intrinsics_check.ll runs the floating-point math
intrinsics of math_intrinsics.ll on one value of each format and on vectors
and compares the bytes of the results with those that LLVM 23's llc gives.
The inputs have exact results, so that they do not depend on the C library's
version. A failed check puts the function's name, and the exit status counts
the failures.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o implementation.s ${TESTDIR}/math_intrinsics.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/math_intrinsics_check.ll &&
  >   cc -w -o check implementation.s check.s -lm &&
  >   ./check || echo "$? failed"
  > fi
