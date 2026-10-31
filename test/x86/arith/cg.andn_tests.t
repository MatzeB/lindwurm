Check zero tests of x & ~y and subset tests (x & y) == y, which ANDN's
flags answer, against committed answers for pairs of edge values.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw bmi1 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o tests.s ${TESTDIR}/andn_tests.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/andn_tests_check.ll &&
  >   cc -w -o check tests.s check.s &&
  >   ./check || echo "$? failed"
  > fi
