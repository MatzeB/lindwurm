  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/minimal2.ll
  .text
  .globl\tfoobar (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfoobar,@function (esc)
  foobar:
  .LBB0_0:
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tfoobar, .Lfunc_end0-foobar (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
