Scalar reads supply full broadcasts without changing memory ordering or width.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/load_splats.ll -o splats.s
  $ cg_test.py --check-regalloc ${TESTDIR}/load_splats_check.ll -o check.s
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cc -w -no-pie splats.s check.s -o check
  >   ./check
  > fi
