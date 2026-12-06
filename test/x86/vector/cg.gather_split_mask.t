The low and high qword compares become a word gather mask in the same lane order.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc "${TESTDIR}/gather_split_mask.ll" -o actual.s
  $ cg_test.py "${TESTDIR}/gather_split_mask_check.ll" -o check.s
  $ cc -w actual.s check.s -o check
  $ if grep -qw avx512dq /proc/cpuinfo && grep -qw avx512bw /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then ./check; fi
  $ llc -O3 -relocation-model=pic "${TESTDIR}/gather_split_mask.ll" -o oracle.s
  $ cc -w oracle.s check.s -o oracle
  $ if grep -qw avx512dq /proc/cpuinfo && grep -qw avx512bw /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then ./oracle; fi
