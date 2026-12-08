Check the 512-bit AES rounds and ternary logic of a target with AVX-512F
and VAES but no AVX-512VL, whole and in YMM halves (wide_no_vl.ll).

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_no_vl.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/wide_no_vl_check.ll" -o check.s
  $ cc -w implementation.s check.s -o check
  $ if grep -qw avx512f /proc/cpuinfo && grep -qw vaes /proc/cpuinfo; then ./check; fi
