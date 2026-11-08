Shared vector plan runtime check, using LLVM-only fixed input and expected bits.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/shared_signed_extracts_check.ll &&
  >   cg_test.py --check-regalloc -o plans.s ${TESTDIR}/shared_signed_extracts.ll &&
  >   cc -w -o plans plans.s check.s &&
  >   ./plans || echo "$? failed"
  > fi
