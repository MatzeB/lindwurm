Native-check exception: byte_shuffles_check.ll runs the chains of
byte_shuffles.ll on a fixed input and compares each result with the one
written out beforehand. A failed check prints its number, and the exit
status counts the failures. The assembly is byte_shuffles_asm.mi; the
comparison runs on x86-64 Linux with AVX2 only.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/byte_shuffles_check.ll &&
  >   cg_test.py --check-regalloc -o shuffles.s ${TESTDIR}/byte_shuffles.ll &&
  >   cc -w -o shuffles shuffles.s check.s &&
  >   ./shuffles || echo "$? failed"
  > fi
