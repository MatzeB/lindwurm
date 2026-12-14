Repeated scalar constants become vector stores on local stack objects.
Local reloads and intervening observable or aliasing stores keep the
scalar form.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py --check-regalloc "${TESTDIR}/constant_store_pattern.ll" -o tested.s
  $ cg_test.py "${TESTDIR}/constant_store_pattern_check.ll" -o checker.s
  $ cc -w tested.s checker.s -o check
  $ if grep -qw avx2 /proc/cpuinfo; then ./check || echo "$? failed"; fi
  $ sed 's/"target-cpu"="haswell"/noimplicitfloat "target-cpu"="haswell"/' "${TESTDIR}/constant_store_pattern.ll" > noimplicit.ll
  $ cg_test.py --function init_pattern noimplicit.ll > noimplicit.out 2>&1
  [1]
  $ grep -m1 -o 'unsupported function attribute noimplicitfloat' noimplicit.out
  unsupported function attribute noimplicitfloat
