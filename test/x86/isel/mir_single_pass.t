Standalone selection inputs use one driver option header and literal output.
pytest collects every .mi test with a RUN line and checks its output blocks
(conftest.py); this file guards against drift between the captured inputs
and the pipeline they were captured from.

  $ PATH=${TESTDIR}/../../..:$PATH

The standalone output is exactly the full pipeline's selection result.

  $ for case in abs load_gep call_extend two_functions; do
  >   cg_test.py --stop-after=x86.isel.x86_select_instructions ${TESTDIR}/pass_${case}.ll > full.mi || exit
  >   cg_test.py ${TESTDIR}/pass_${case}.mi > standalone.mi || exit
  >   diff -u standalone.mi full.mi || exit
  > done
