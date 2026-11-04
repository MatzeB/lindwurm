Incoming byval fields and local objects retain symbolic frame addresses through
calls, including a maintained frame pointer and dynamic outgoing call areas.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if grep -qw avx2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc "${TESTDIR}/stack_addresses.ll" -o tested.s &&
  >   cg_test.py --check-regalloc "${TESTDIR}/stack_addresses_check.ll" -o checker.s &&
  >   cc -w tested.s checker.s -o checker &&
  >   ./checker || echo "$? failed"
  > fi
