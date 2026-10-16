Keep: whole-pipeline subtraction, result-register copy and assembly directives.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o - ${TESTDIR}/simple_sub.ll
  .text
  .globl\tadd_two (esc)
  .p2align\t4, 0x90 (esc)
  .type\tadd_two,@function (esc)
  add_two:
  \t.cfi_startproc (esc)
  \tmovq\t%rdi, %rax (esc)
  \tsubl\t%esi, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tadd_two, .Lfunc_end0-add_two (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
