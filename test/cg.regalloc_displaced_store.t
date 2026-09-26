  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/regalloc_displaced_store.ll
  .text
  .globl\tfib (esc)
  .p2align\t4, 0x90 (esc)
  .type\tfib,@function (esc)
  fib:
  \tcmpq\t$2, %rdi (esc)
  \tjb\t.LBB0_5 (esc)
  \tsubq\t$24, %rsp (esc)
  \tincq\t%rdi (esc)
  \txorl\t%eax, %eax (esc)
  \tmovq\t%r15, (%rsp) (esc)
  \tmovq\t%r14, 8(%rsp) (esc)
  \tmovq\t%rdi, %r15 (esc)
  \tmovq\t%rax, %r14 (esc)
  \t.p2align\t4 (esc)
  .LBB0_2:
  \tleaq\t-3(%r15), %rdi (esc)
  \tcallq\tfib@PLT (esc)
  \taddq\t%rax, %r14 (esc)
  \tdecq\t%r15 (esc)
  \tcmpq\t$3, %r15 (esc)
  \tjae\t.LBB0_2 (esc)
  \tleaq\t1(%r14), %rax (esc)
  \tmovq\t8(%rsp), %r14 (esc)
  \tmovq\t(%rsp), %r15 (esc)
  \taddq\t$24, %rsp (esc)
  .LBB0_4:
  \tretq (esc)
  .LBB0_5:
  \tmovl\t$1, %eax (esc)
  \tjmp\t.LBB0_4 (esc)
  .Lfunc_end0:
  .size\tfib, .Lfunc_end0-fib (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
