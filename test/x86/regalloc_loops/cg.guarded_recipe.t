Both placements of the vector constant must produce the same stores and
call count. Each MIR input selects its own mode in its RUN header.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ]; then
  >   cg_test.py --check-regalloc -o check.s ${TESTDIR}/guarded_recipe_check.ll || exit 1
  >   for name in guarded_recipe_baseline_asm guarded_recipe_asm; do
  >     cg_test.py --asm full -o loop.s "${TESTDIR}/$name.mi" &&
  >     cc -w -o check loop.s check.s &&
  >     ./check || exit 1
  >   done
  > fi
