Packed byte/word saturation preserves overflow bounds and subtraction order.
Dword lanes become other vector operations (cg.saturation_lanes.t); odd and
wide vectors legalize first.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/packed_saturation.ll" > saturation.s
  $ cg_test.py --check-regalloc "${TESTDIR}/packed_saturation_check.ll" > check.s
  $ cc -w saturation.s check.s -o check
  $ ./check
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && grep -qw avx2 /proc/cpuinfo; then ./check avx2; fi
