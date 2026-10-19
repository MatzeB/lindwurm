Native-check exception: shuffle_chains_check.ll runs the shuffles of
shuffle_chains.ll on fixed inputs and compares each result with the one
written out beforehand. A failed check prints its number, and the exit
status counts the failures. The assembly is shuffle_chains_asm.mi; the
comparison runs on x86-64 Linux with AVX2 only.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/shuffle_chains_check.ll &&
  >   cg_test.py --check-regalloc -o chains.s ${TESTDIR}/shuffle_chains.ll &&
  >   cc -w -o chains chains.s check.s &&
  >   ./chains || echo "$? failed"
  > fi
