AVX truncations use packed register and memory forms, including on AVX1.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/avx_cvtt.ll" -o check.s
  $ grep -Ec 'vcvttpd2dqy[[:space:]]+\(' check.s
  1
  $ grep -Ec 'vcvttps2dq[[:space:]]+\(' check.s
  1
  $ grep -Ec 'vcvttps2dq[[:space:]]+%ymm' check.s
  1
  $ cc -w check.s -o check
  $ if grep -qw avx /proc/cpuinfo; then
  >   ./check
  > fi
