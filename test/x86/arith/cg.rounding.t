Native check: rounding_check.ll runs the rounding intrinsics of
rounding.ll, selected as SSE4.1's roundss/roundsd/roundps/roundpd and their
VEX forms, and compares every result with libm's floor, ceil, trunc, rint,
nearbyint and roundeven. A failed check prints its number, and the
exit status counts the failures. The assembly is rounding_asm.mi; the check
runs on x86-64 Linux with AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/rounding_check.ll &&
  >   cg_test.py -o rounding.s ${TESTDIR}/rounding.ll &&
  >   cc -w -o rounding rounding.s check.s -lm &&
  >   ./rounding || echo "$? failed"
  > fi
