  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/address_displacement.ll
  .text
  .globl\tload_multiply_store (esc)
  .p2align\t4, 0x90 (esc)
  .type\tload_multiply_store,@function (esc)
  load_multiply_store:
  \timull\t16(%rdi), %esi (esc)
  \tmovl\t%esi, 16(%rdi) (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tload_multiply_store, .Lfunc_end0-load_multiply_store (esc)
  .text
  .globl\talso_passed (esc)
  .p2align\t4, 0x90 (esc)
  .type\talso_passed,@function (esc)
  also_passed:
  \tleaq\t16(%rdi), %rax (esc)
  \tmovl\t$1, 16(%rdi) (esc)
  \tmovq\t%rax, %rdi (esc)
  \tjmp\tuse@PLT (esc)
  .Lfunc_end1:
  .size\talso_passed, .Lfunc_end1-also_passed (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
