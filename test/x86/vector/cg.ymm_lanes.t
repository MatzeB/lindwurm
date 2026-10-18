Native-check exception: ymm_lanes_check.ll runs the lane operations of
256-bit vectors of ymm_lanes.ll on fixed inputs and compares each result
with the one written out beforehand. A failed check prints its number, and
the exit status counts the failures. The assembly is ymm_lanes_asm.mi; the
comparison runs on x86-64 Linux with AVX2 only.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/ymm_lanes_check.ll &&
  >   cg_test.py --check-regalloc -o lanes.s ${TESTDIR}/ymm_lanes.ll &&
  >   cc -w -o lanes lanes.s check.s &&
  >   ./lanes || echo "$? failed"
  > fi
