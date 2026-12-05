Check memory folding across parallel wide intrinsics and preserve an aliasing store.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/wide_fold_state.ll" -o implementation.s
  $ cg_test.py "${TESTDIR}/wide_fold_state_check.ll" -o check.s
  $ cc -w implementation.s check.s -o check
  $ if grep -qw avx512f /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo && grep -qw vpclmulqdq /proc/cpuinfo; then ./check; fi

Both halves of the independent read fold. The aliasing read stays separate.

  $ grep -c 'vpternlogq.*(' implementation.s
  2
