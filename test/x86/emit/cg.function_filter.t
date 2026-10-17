Keep: driver filtering/order, missing-function diagnostics and output handling.
function_filter_asm.mi has the assembly of a selected definition.

  $ PATH=${TESTDIR}/../../..:$PATH

Repeated selections compile in module order, without duplicate output.

  $ cg_test.py ${TESTDIR}/function_filter.ll -o full.s
  $ cg_test.py --function second --function first --function second ${TESTDIR}/function_filter.ll -o selected.s
  $ cmp full.s selected.s

Missing names and declarations fail before opening the output file.

  $ cg_test.py --function external --function missing ${TESTDIR}/function_filter.ll -o missing.s 2>error.txt
  [2]
  $ tail -1 error.txt
  cg_test.py: error: function definitions not found: external, missing
  $ test ! -e missing.s

Pass stop points apply only to the selected definition.

  $ cg_test.py --function second --stop-after=isel.llvm2mir.llvm2mir ${TESTDIR}/function_filter.ll 2>/dev/null | grep '^func @'
  func @second {
