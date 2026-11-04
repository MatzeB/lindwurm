Scalar float-to-integer-to-float round trips in XMM registers against the
same conversions in separate functions: the SSE2 ones everywhere, the
AVX-512DQ ones where the CPU has them.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/fp_round_trip.ll -o round_trip.s
  $ cg_test.py ${TESTDIR}/fp_round_trip_check.ll -o check.s
  $ cc -w round_trip.s check.s -o check
  $ ./check
  $ if grep -qw avx512dq /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo; then ./check dq; fi
