  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py --check-regalloc -o - ${TESTDIR}/regalloc_boundary_values.ll
  .text
  .globl\tboundary_join (esc)
  .p2align\t4, 0x90 (esc)
  .type\tboundary_join,@function (esc)
  boundary_join:
  \tpushq\t%rbx (esc)
  \tsubq\t$16, %rsp (esc)
  \ttestb\t%dil, %dil (esc)
  \tmovq\tobserved@GOTPCREL(%rip), %rbx (esc)
  \tje\t.LBB0_2 (esc)
  \tmovups\t%xmm0, (%rsp) (esc)
  \tcallq\tboundary_clobber@PLT (esc)
  \tmovups\t(%rsp), %xmm0 (esc)
  \tmovsd\t%xmm0, (%rbx) (esc)
  \tmovsd\t.Lconst.boundary_join.f64.4014000000000000(%rip), %xmm1 (esc)
  \tjmp\t.LBB0_3 (esc)
  .LBB0_2:
  \tmovsd\t.Lconst.boundary_join.f64.4000000000000000(%rip), %xmm1 (esc)
  \tmovups\t%xmm0, (%rsp) (esc)
  .LBB0_3:
  \taddsd\t%xmm1, %xmm0 (esc)
  \taddq\t$16, %rsp (esc)
  \tpopq\t%rbx (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tboundary_join, .Lfunc_end0-boundary_join (esc)
  .section\t.rodata (esc)
  .p2align\t3 (esc)
  .type\t.Lconst.boundary_join.f64.4000000000000000,@object (esc)
  .Lconst.boundary_join.f64.4000000000000000:
  \t.quad\t4611686018427387904 (esc)
  .size\t.Lconst.boundary_join.f64.4000000000000000, 8 (esc)
  .section\t.rodata (esc)
  .p2align\t3 (esc)
  .type\t.Lconst.boundary_join.f64.4014000000000000,@object (esc)
  .Lconst.boundary_join.f64.4014000000000000:
  \t.quad\t4617315517961601024 (esc)
  .size\t.Lconst.boundary_join.f64.4014000000000000, 8 (esc)
  .text
  .globl\tsibling_restores (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsibling_restores,@function (esc)
  sibling_restores:
  \tpushq\t%r15 (esc)
  \tpushq\t%r14 (esc)
  \tpushq\t%r13 (esc)
  \tpushq\t%r12 (esc)
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rdx, %r15 (esc)
  \tmovq\t%rbx, %r13 (esc)
  \tmovq\t%rdi, %r12 (esc)
  \tmovq\t%rsi, %r14 (esc)
  \txorl\t%ebx, %ebx (esc)
  \tjmp\t.LBB1_2 (esc)
  \t.p2align\t4 (esc)
  .LBB1_1:
  \tincl\t%ebx (esc)
  \tcallq\tboundary_clobber@PLT (esc)
  .LBB1_2:
  \tcmpl\t%r14d, %ebx (esc)
  \tjb\t.LBB1_1 (esc)
  \ttestb\t%r15b, %r15b (esc)
  \tjne\t.LBB1_5 (esc)
  \tmovq\t%r12, %rdi (esc)
  \tmovq\t%r13, %rbx (esc)
  \taddq\t$8, %rsp (esc)
  \tpopq\t%r12 (esc)
  \tpopq\t%r13 (esc)
  \tpopq\t%r14 (esc)
  \tpopq\t%r15 (esc)
  \tjmp\ttake_right@PLT (esc)
  .LBB1_5:
  \tmovq\t%r12, %rdi (esc)
  \tmovq\t%r13, %rbx (esc)
  \taddq\t$8, %rsp (esc)
  \tpopq\t%r12 (esc)
  \tpopq\t%r13 (esc)
  \tpopq\t%r14 (esc)
  \tpopq\t%r15 (esc)
  \tjmp\ttake_left@PLT (esc)
  .Lfunc_end1:
  .size\tsibling_restores, .Lfunc_end1-sibling_restores (esc)
  .bss
  .p2align\t3 (esc)
  .globl\tobserved (esc)
  .type\tobserved,@object (esc)
  observed:
  \t.zero\t8 (esc)
  .size\tobserved, 8 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
