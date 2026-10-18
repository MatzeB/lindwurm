AVX-512 admits gathers without FastGather, but explicit avoidance and slow
AVX2-only tuning keep scalar loads. Compare all three with scalar IR loads.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if rg -q '\bavx512f\b' /proc/cpuinfo; then
  >   cg_test.py --check-regalloc ${TESTDIR}/gather_avx512_policy.ll -o gathers.s || exit 1
  >   cg_test.py --check-regalloc ${TESTDIR}/gather_avx512_policy_check.ll -o check.s || exit 1
  >   cc -w gathers.s check.s -o check || exit 1
  >   ./check || exit 1
  > fi
