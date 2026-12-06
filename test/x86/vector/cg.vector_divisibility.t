Packed divisibility, including a ZMM gather with inactive invalid indices.
The scalar return values are checked against the same program built by llc.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc "${TESTDIR}/vector_divisibility.ll" -o actual.s
  $ cg_test.py "${TESTDIR}/vector_divisibility_check.ll" -o check.s
  $ cc -w actual.s check.s -o check
  $ if grep -qw avx512dq /proc/cpuinfo && grep -qw avx512bw /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then ./check; fi
  $ llc -O3 -relocation-model=pic "${TESTDIR}/vector_divisibility.ll" -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ if grep -qw avx512dq /proc/cpuinfo && grep -qw avx512bw /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then ./oracle; fi
