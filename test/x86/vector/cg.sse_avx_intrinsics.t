Native check: sse_avx_intrinsics_check.ll runs the COMISS/UCOMISD
intrinsics of sse_avx_intrinsics.ll on pairs of zeros, ones, infinities and
NaNs against fcmp, cmp.ss against its mask and fmaddsub against llvm.fma. A
failed check prints its name and pair; the exit status counts the failures.
The assembly is sse_avx_intrinsics_asm.mi; the check runs on x86-64 Linux
with AVX2 and FMA.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo && grep -qw fma /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/sse_avx_intrinsics_check.ll &&
  >   cg_test.py -o tested.s ${TESTDIR}/sse_avx_intrinsics.ll &&
  >   cc -w -o tested tested.s check.s &&
  >   ./tested || echo "$? failed"
  > fi
