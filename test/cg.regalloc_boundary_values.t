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
  .bss
  .p2align\t3 (esc)
  .globl\tobserved (esc)
  .type\tobserved,@object (esc)
  observed:
  \t.zero\t8 (esc)
  .size\tobserved, 8 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
