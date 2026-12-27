Calls through targets in their stack slots (call_target_reload.ll) run with
their arguments, results and stack: six of them read the target from the
slot, rsp- or rbp-relative.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc -o calls.s ${TESTDIR}/call_target_reload.ll
  $ grep -cE 'callq[[:space:]]+\*-?[0-9]+\(%r[sb]p\)' calls.s
  6
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/call_target_reload_check.ll &&
  >   cc -w -o check calls.s check.s &&
  >   ./check || echo "$? failed"
  > fi
