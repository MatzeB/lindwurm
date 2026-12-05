A profiled loop can restore a rematerializable vector on its rare arm only.
The other arm kills the vector register and must still execute its calls.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ]; then
  >   cg_test.py --asm full --start-before=x86.regalloc.x86_allocate_registers --check-regalloc --regalloc-experiment=defer-guarded-recipes -o loop.s ${TESTDIR}/guarded_recipe_asm.mi &&
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/guarded_recipe_check.ll &&
  >   cc -w -o check loop.s check.s &&
  >   ./check || echo "$? failed"
  > fi
