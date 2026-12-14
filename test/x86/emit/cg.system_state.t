Run the intrinsics of system_state.ll that user code may run.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw avx /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o state.s ${TESTDIR}/system_state.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/system_state_check.ll &&
  >   cc -w -o check state.s check.s &&
  >   ./check || echo "$? failed"
  > fi
