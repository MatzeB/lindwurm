  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py --check-regalloc ${TESTDIR}/regalloc_tied_edge_hint.ll
  .text
  .globl\ttied_edge_hint (esc)
  .p2align\t4, 0x90 (esc)
  .type\ttied_edge_hint,@function (esc)
  tied_edge_hint:
  \tmovq\t%rsi, %rax (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tmovl\t%edi, (%rcx) (esc)
  \trorxl\t$25, %eax, %edi (esc)
  \txorl\t%edx, %edi (esc)
  \tleal\t5(%rdi), %eax (esc)
  \tdecl\t%r8d (esc)
  \tjne\t.LBB0_1 (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\ttied_edge_hint, .Lfunc_end0-tied_edge_hint (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
