Native check: narrow_chunks_check.ll runs the extensions of narrow_chunks.ll,
whose source chunks would be narrower than a register, and compares every
lane with a scalar extension. A failed check puts its name, and the exit status counts the
failures. The assembly is narrow_chunks_asm.mi; the check runs on x86-64
Linux with AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py -o check.s ${TESTDIR}/narrow_chunks_check.ll &&
  >   cg_test.py -o module.s ${TESTDIR}/narrow_chunks.ll &&
  >   cc -w -o narrow check.s module.s &&
  >   ./narrow || echo "$? failed"
  > fi
