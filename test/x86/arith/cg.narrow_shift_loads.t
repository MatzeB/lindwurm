LLVM IR oracle for narrow_shift_loads.mi: every byte and word value,
simultaneous arithmetic/logical shifts, a loaded count and volatile loads.
References use i32 shifts, independent of the narrow-load extension choice.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc -o shifts.s ${TESTDIR}/narrow_shift_loads.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/narrow_shift_loads_check.ll &&
  >   cc -w -o check shifts.s check.s &&
  >   ./check || echo "$? failed"
  > fi
