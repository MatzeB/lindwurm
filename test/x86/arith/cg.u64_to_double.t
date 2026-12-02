Convert unsigned 64-bit integers to double through the 2**52/2**84 bias
pair, without and with AVX, against a reference built from the signed
conversion: edge values around 2**53 and 2**63 and 400000 random ones.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/u64_to_double.ll -o convert.s || exit 1
  $ cg_test.py ${TESTDIR}/u64_to_double_check.ll -o check.s || exit 1
  $ cc -w check.s convert.s -o check || exit 1
  $ if grep -qw avx2 /proc/cpuinfo; then ./check avx; else ./check; fi
