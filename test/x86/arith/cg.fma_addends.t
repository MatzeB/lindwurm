Signed FMA selection preserves rounding, signed zero and every packed lane.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/fma_addends.ll -o addends.s
  $ cg_test.py --check-regalloc ${TESTDIR}/fma_addends_check.ll -o check.s
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo && grep -qw fma /proc/cpuinfo; then
  >   cc -w -no-pie addends.s check.s -o check
  >   ./check
  > fi
