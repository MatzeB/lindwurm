Check zero/sign extension through transparent phi cycles, including a raw
64-bit input whose high bits must be cleared after truncation to i32.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o cycles.s ${TESTDIR}/extension_cycles.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/extension_cycles_check.ll &&
  >   cc -w -o check cycles.s check.s &&
  >   ./check || echo "$? failed"
  > fi
