Lanes taken out of ZMM registers and stored (zmm_lanes.ll), checked on CPUs
with AVX-512.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx512bw /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo && grep -qw avx512dq /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o lanes.s ${TESTDIR}/zmm_lanes.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/zmm_lanes_check.ll &&
  >   cc -w -o check lanes.s check.s &&
  >   ./check || echo "$? failed"
  > fi
