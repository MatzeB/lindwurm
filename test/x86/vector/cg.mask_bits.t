Native-check exception: mask_bits_check.ll compares the masks that the
functions of mask_bits.ll make of vector compares with the ones computed
beforehand. A failed check prints its number, and the exit status counts
the failures. The assembly is mask_bits_asm.mi; the comparison runs on
x86-64 Linux with AVX2 only.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/mask_bits_check.ll &&
  >   cg_test.py --check-regalloc -o bits.s ${TESTDIR}/mask_bits.ll &&
  >   cc -w -o bits bits.s check.s &&
  >   ./bits || echo "$? failed"
  > fi
