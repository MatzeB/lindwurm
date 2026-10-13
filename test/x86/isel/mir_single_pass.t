Standalone selection inputs use one driver option header and literal output.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ for case in abs load_gep call_extend; do
  >   cg_test.py --check ${TESTDIR}/pass_${case}.mi || exit
  > done

The standalone output is exactly the full pipeline's selection result.

  $ for case in abs load_gep call_extend; do
  >   cg_test.py --stop-after=x86.isel.x86_select_instructions ${TESTDIR}/pass_${case}.ll > full.mi || exit
  >   cg_test.py ${TESTDIR}/pass_${case}.mi > standalone.mi || exit
  >   diff -u standalone.mi full.mi || exit
  > done
