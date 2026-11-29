Runs prologue_spill_pushes.ll, whose spills at the frame setup become pushes,
with prologue_spill_pushes_check.ll: the values the functions keep in the
pushed slots, and unwinding through them. Silent success; failures print
their names.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cg_test.py --check-regalloc ${TESTDIR}/prologue_spill_pushes.ll -o pushes.s &&
  >   cg_test.py --check-regalloc ${TESTDIR}/prologue_spill_pushes_check.ll -o check.s &&
  >   cc -w pushes.s check.s -o check &&
  >   ./check
  > fi
