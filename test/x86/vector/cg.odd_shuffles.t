Shuffles of vectors with an odd number of lanes take the right ones.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/odd_shuffles.ll -o functions.s
  $ cg_test.py --check-regalloc ${TESTDIR}/odd_shuffles_check.ll -o check.s
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo && grep -qw f16c /proc/cpuinfo; then
  >   cc -w functions.s check.s -o check
  >   ./check
  > fi
