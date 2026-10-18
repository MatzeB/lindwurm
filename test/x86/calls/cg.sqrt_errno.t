Native check: sqrt_errno_check.ll runs the sqrt and sqrtf calls of
sqrt_errno.ll, which partially_inline_libcalls turns into sqrtsd/sqrtss with
the library call kept for negative and NaN arguments. Results must be right
on both paths, errno must stay as it was where the instruction computes the
root and become EDOM for a negative argument. A failed check prints its
number, and the exit status counts the failures. The assembly is
sqrt_errno_asm.mi; the check runs on x86-64 Linux.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py -o check.s ${TESTDIR}/sqrt_errno_check.ll &&
  >   cg_test.py -o sqrt.s ${TESTDIR}/sqrt_errno.ll &&
  >   cc -w -o sqrt sqrt.s check.s -lm &&
  >   ./sqrt || echo "$? failed"
  > fi
