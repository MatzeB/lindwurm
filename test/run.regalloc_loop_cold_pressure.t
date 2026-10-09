A loop whose peak register demand is on a rare path keeps the callee-saved
values it does not need on its hot path in their registers: they are stored
and restored on that rare path, not pushed and popped on every call.

  $ [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null || exit 80
  $ PATH=${TESTDIR}/..:$PATH
  $ cg_test.py -o cold.s ${TESTDIR}/regalloc_loop_cold_pressure.ll
  $ grep -c 'push' cold.s
  0
  [1]
  $ cg_test.py -o check.s ${TESTDIR}/regalloc_loop_cold_pressure_check.ll
  $ cc -w -o cold cold.s check.s
  $ ./cold
  loop cold pressure: OK
