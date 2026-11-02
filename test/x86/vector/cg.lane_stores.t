Stores of single vector lanes (lane_stores.ll), checked byte for byte on
CPUs with AVX2.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o lanes.s ${TESTDIR}/lane_stores.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/lane_stores_check.ll &&
  >   cc -w -o check lanes.s check.s &&
  >   ./check || echo "$? failed"
  > fi
