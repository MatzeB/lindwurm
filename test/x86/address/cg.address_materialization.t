  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --check-regalloc ${TESTDIR}/address_materialization.ll
  .text
  .globl\tconditional_materialization (esc)
  .p2align\t4, 0x90 (esc)
  .type\tconditional_materialization,@function (esc)
  conditional_materialization:
  \ttestb\t$1, %sil (esc)
  \tjne\t.LBB0_2 (esc)
  \tmovl\t16(%rdi), %eax (esc)
  \tretq (esc)
  .LBB0_2:
  \tsubq\t$8, %rsp (esc)
  \tleaq\t16(%rdi), %rax (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t%rax, %rdi (esc)
  \tcallq\tconsume_pointer@PLT (esc)
  \tmovq\t(%rsp), %rdi (esc)
  \taddq\t$8, %rsp (esc)
  \tmovl\t16(%rdi), %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tconditional_materialization, .Lfunc_end0-conditional_materialization (esc)
  .text
  .globl\tcovered_materialization (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcovered_materialization,@function (esc)
  covered_materialization:
  \ttestb\t$1, %cl (esc)
  \tleaq\t16(%rdi), %rdi (esc)
  \tmovl\t(%rdi), %eax (esc)
  \tjne\t.LBB1_2 (esc)
  \tmovq\t%rdi, (%rdx) (esc)
  \tretq (esc)
  .LBB1_2:
  \tmovq\t%rdi, (%rsi) (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tcovered_materialization, .Lfunc_end1-covered_materialization (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
