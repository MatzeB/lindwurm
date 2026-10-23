Check count wrapping and low-bit extraction against committed mask data.
Only the runtime execution needs BMI2; the assembly test covers selection.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null && grep -qw bmi2 /proc/cpuinfo; then
  >   cg_test.py --check-regalloc -o shifts.s ${TESTDIR}/shift_masks.ll &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/shift_masks_check.ll &&
  >   cc -w -o check shifts.s check.s &&
  >   ./check || echo "$? failed"
  > fi
