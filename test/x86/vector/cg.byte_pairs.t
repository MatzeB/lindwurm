SSE2 byte builds retain untouched lanes and narrow stores. The LLVM checker
also tries every byte pair with nonzero upper scalar bits.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o pairs.s ${TESTDIR}/byte_pairs.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/byte_pairs_check.ll &&
  >   cc -w -o check pairs.s check.s &&
  >   ./check || echo "$? failed"
  > fi
