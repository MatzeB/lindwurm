Narrow `signext` and `zeroext` arguments and results arrive extended, which
LLVM's code relies on and ours often does not, so llc compiles the side that
receives them. The assembly is narrow_extensions_asm.mi and
narrow_results_asm.mi.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v c++ > /dev/null && command -v llc > /dev/null; then
  >   llc -relocation-model=pic -filetype=obj -o callee.o ${TESTDIR}/narrow_extensions_callee.ll &&
  >   cg_test.py -o caller.s ${TESTDIR}/narrow_extensions.ll &&
  >   c++ -w -o narrow caller.s callee.o &&
  >   ./narrow || echo "$? failed"
  >   llc -relocation-model=pic -filetype=obj -o check.o ${TESTDIR}/narrow_results_check.ll &&
  >   cg_test.py -o results.s ${TESTDIR}/narrow_results.ll &&
  >   cc -w -o results results.s check.o &&
  >   ./results || echo "$? failed"
  > fi
