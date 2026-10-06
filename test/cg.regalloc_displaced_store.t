  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/regalloc_displaced_store.ll
  .text
  .globl\tfib (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfib,@function (esc)
  fib:
  \tmovl\t$1, %eax (esc)
  \tcmpq\t$2, %rdi (esc)
  \tjb\t.LBB0_4 (esc)
  \tpushq\t%r15 (esc)
  \tpushq\t%rbx (esc)
  \tsubq\t$8, %rsp (esc)
  \tleaq\t1(%rdi), %rbx (esc)
  \txorl\t%eax, %eax (esc)
  \tmovq\t%rax, %r15 (esc)
  \t.p2align\t4 (esc)
  .LBB0_2:
  \tleaq\t-3(%rbx), %rdi (esc)
  \tcallq\tfib@PLT (esc)
  \taddq\t%rax, %r15 (esc)
  \tdecq\t%rbx (esc)
  \tcmpq\t$3, %rbx (esc)
  \tjae\t.LBB0_2 (esc)
  \tleaq\t1(%r15), %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tpopq\t%rbx (esc)
  \tpopq\t%r15 (esc)
  .LBB0_4:
  \tretq (esc)
  .Lfunc_end0:
  .size\tfib, .Lfunc_end0-fib (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
