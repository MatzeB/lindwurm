  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --check-regalloc -o - ${TESTDIR}/regalloc_preserve_eviction.ll
  .text
  .globl\tvisit (esc)
  .p2align\t4, 0x90 (esc)
  .type\tvisit,@function (esc)
  visit:
  \ttestq\t%rdi, %rdi (esc)
  \tje\t.LBB0_2 (esc)
  \tsubq\t$8, %rsp (esc)
  \tmovq\t(%rdi), %rax (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t%rax, %rdi (esc)
  \tcallq\tconsume@PLT (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tmovq\t8(%rax), %rdi (esc)
  \tcallq\tconsume@PLT (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tmovq\t16(%rax), %rdi (esc)
  \tcallq\tconsume@PLT (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tmovq\t24(%rax), %rdi (esc)
  \tcallq\tconsume@PLT (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .LBB0_2:
  \tretq (esc)
  .Lfunc_end0:
  .size\tvisit, .Lfunc_end0-visit (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
