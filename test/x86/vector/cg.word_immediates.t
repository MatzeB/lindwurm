LLVM IR oracle for word_immediates.mi: all defined shuffle lanes, scalar
zero builds, negative cases and exact-width memory forms. Inputs and outputs
are unaligned; output canaries catch widening a short store.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o words.s ${TESTDIR}/word_immediates.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/word_immediates_check.ll &&
  >   cc -w -o check words.s check.s &&
  >   ./check || echo "$? failed"
  > fi
