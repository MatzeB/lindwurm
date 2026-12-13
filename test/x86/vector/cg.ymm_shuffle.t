Native-check exception: ymm_shuffle_check.ll runs the shuffles of 256-bit
vectors of ymm_shuffle.ll, which AVX2 selects as vperm2i128, vpermq, vpermd
and the shuffles within the halves (x86/isel/shuffle_plan.py), on fixed
inputs and compares each result with the one computed beforehand. A failed
check prints its number, and the exit status counts the failures. The
assembly is ymm_shuffle_asm.mi; the comparison runs on x86-64 Linux with
AVX2 only.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/ymm_shuffle_check.ll &&
  >   cg_test.py -o shuffle.s ${TESTDIR}/ymm_shuffle.ll &&
  >   cc -w -o shuffle shuffle.s check.s &&
  >   ./shuffle || echo "$? failed"
  > fi
