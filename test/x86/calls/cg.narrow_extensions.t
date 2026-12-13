Narrow `signext` and `zeroext` arguments arrive extended to 32 bits, which
LLVM's callees rely on and ours do not, so llc compiles the callees. The
assembly of the calls is narrow_extensions_asm.mi.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v c++ > /dev/null && command -v llc > /dev/null; then
  >   llc -relocation-model=pic -filetype=obj -o callee.o ${TESTDIR}/narrow_extensions_callee.ll &&
  >   cg_test.py -o caller.s ${TESTDIR}/narrow_extensions.ll &&
  >   c++ -w -o narrow caller.s callee.o &&
  >   ./narrow || echo "$? failed"
  > fi
