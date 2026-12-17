Halving reductions count every lane once; without reassoc the order stays.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/reduce_halving.ll -o functions.s
  $ cg_test.py --check-regalloc ${TESTDIR}/reduce_halving_check.ll -o check.s
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo && grep -qw fma /proc/cpuinfo && grep -qw f16c /proc/cpuinfo; then
  >   cc -w -no-pie functions.s check.s -o check
  >   ./check
  > fi
