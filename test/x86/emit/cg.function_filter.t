Keep: driver filtering/order, missing-function diagnostics and output handling.

  $ PATH=${TESTDIR}/../../..:$PATH

Selecting the second definition preserves its original function number and globals.

  $ cg_test.py --function second ${TESTDIR}/function_filter.ll
  .text
  .globl\tsecond (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsecond,@function (esc)
  second:
  \t.cfi_startproc (esc)
  \tmovl\t$2, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tsecond, .Lfunc_end1-second (esc)
  \t.cfi_endproc (esc)
  .data
  .p2align\t2 (esc)
  .globl\tdata (esc)
  .type\tdata,@object (esc)
  data:
  \t.long\t42 (esc)
  .size\tdata, 4 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)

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
