Keep: whole-pipeline constant-return assembly, symbols and function directives.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/../../inputs/minimal.ll
  .text
  .globl\tfoobar (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfoobar,@function (esc)
  foobar:
  \tmovl\t$42, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tfoobar, .Lfunc_end0-foobar (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
