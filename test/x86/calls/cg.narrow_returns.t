Narrow results between llpc and llc in both directions (narrow_returns.ll):
callees that leave the bits above an i8 or i16 result dirty, comparisons
returned as AL alone, zeroext and signext i1 results, tail calls, fastcc
functions and invokes. narrow_returns_check.ll reads each result extended
both ways and reports what differs. Linking needs a C++ runtime for the
invokes' personality; it runs on x86-64 Linux only.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v clang++ > /dev/null && command -v llc > /dev/null; then
  >   cg_test.py --check-regalloc -o callee_llpc.s ${TESTDIR}/narrow_returns.ll &&
  >   cg_test.py -o check_llpc.s ${TESTDIR}/narrow_returns_check.ll &&
  >   llc -O3 -relocation-model=pic -o callee_llc.s ${TESTDIR}/narrow_returns.ll &&
  >   llc -O3 -relocation-model=pic -o check_llc.s ${TESTDIR}/narrow_returns_check.ll &&
  >   for callee in llpc llc; do
  >     for caller in llpc llc; do
  >       clang++ -w -o run callee_$callee.s check_$caller.s 2> /dev/null &&
  >       ./run || echo "callee $callee, caller $caller: $? failed"
  >     done
  >   done
  > fi
