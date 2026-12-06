The extract of a gather's comparison mask keeps the last active lane or fallback.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc "${TESTDIR}/gather_last_active.ll" -o actual.s
  $ cg_test.py "${TESTDIR}/gather_last_active_check.ll" -o check.s
  $ cc -w actual.s check.s -o check
  $ llc -O3 -relocation-model=pic "${TESTDIR}/gather_last_active.ll" -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ if grep -qw avx512bw /proc/cpuinfo && grep -qw avx512dq /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then ./check && ./oracle; fi
