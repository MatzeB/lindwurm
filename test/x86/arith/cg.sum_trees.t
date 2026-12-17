Chains of sums become trees that read every operand once.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/sum_trees.ll -o functions.s
  $ cg_test.py --check-regalloc ${TESTDIR}/sum_trees_check.ll -o check.s
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo && grep -qw fma /proc/cpuinfo; then
  >   cc -w -no-pie functions.s check.s -o check
  >   ./check
  > fi
