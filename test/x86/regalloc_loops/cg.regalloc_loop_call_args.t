  $ PATH=${TESTDIR}/../../..:$PATH

No copies of %cx and %cy out of XMM0 and XMM1 before the loop, and the
loop body computes the call's arguments straight into their registers:

  $ cg_test.py ${TESTDIR}/regalloc_loop_call_args.ll
  .text
  .globl\tloop_call_args (esc)
  .p2align\t4, 0x90 (esc)
  .type\tloop_call_args,@function (esc)
  loop_call_args:
  \tpushq\t%r15 (esc)
  \tpushq\t%r14 (esc)
  \tsubq\t$72, %rsp (esc)
  \tmovups\t%xmm1, (%rsp) (esc)
  \tmovups\t%xmm0, 16(%rsp) (esc)
  \txorps\t%xmm3, %xmm3 (esc)
  \tmovl\t$1, %r15d (esc)
  \txorps\t%xmm4, %xmm4 (esc)
  \tmovq\t%rdi, %r14 (esc)
  \tjmp\t.LBB0_3 (esc)
  \t.p2align\t4 (esc)
  .LBB0_1:
  \tcmpl\t%r14d, %r15d (esc)
  \tjae\t.LBB0_4 (esc)
  \tincl\t%r15d (esc)
  \tmovups\t(%rsp), %xmm1 (esc)
  \tmovups\t16(%rsp), %xmm0 (esc)
  \tmovups\t48(%rsp), %xmm4 (esc)
  \tmovups\t32(%rsp), %xmm3 (esc)
  .LBB0_3:
  \tmovaps\t%xmm4, %xmm5 (esc)
  \tmulsd\t%xmm4, %xmm5 (esc)
  \tmulsd\t%xmm3, %xmm4 (esc)
  \tmovaps\t%xmm3, %xmm6 (esc)
  \tmulsd\t%xmm3, %xmm6 (esc)
  \tsubsd\t%xmm6, %xmm5 (esc)
  \tmovaps\t%xmm5, %xmm3 (esc)
  \taddsd\t%xmm0, %xmm3 (esc)
  \tmovaps\t%xmm4, %xmm5 (esc)
  \taddsd\t%xmm4, %xmm5 (esc)
  \tmovaps\t%xmm5, %xmm4 (esc)
  \taddsd\t%xmm1, %xmm4 (esc)
  \tmovaps\t%xmm3, %xmm0 (esc)
  \tmovaps\t%xmm4, %xmm1 (esc)
  \tmovups\t%xmm4, 32(%rsp) (esc)
  \tmovups\t%xmm3, 48(%rsp) (esc)
  \tcallq\thypot@PLT (esc)
  \tmovsd\t.Lconst.loop_call_args.f64.4010000000000000(%rip), %xmm1 (esc)
  \tucomisd\t%xmm0, %xmm1 (esc)
  \tja\t.LBB0_1 (esc)
  .LBB0_4:
  \taddq\t$72, %rsp (esc)
  \tpopq\t%r14 (esc)
  \tpopq\t%r15 (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tloop_call_args, .Lfunc_end0-loop_call_args (esc)
  .section\t.rodata (esc)
  .p2align\t3 (esc)
  .type\t.Lconst.loop_call_args.f64.4010000000000000,@object (esc)
  .Lconst.loop_call_args.f64.4010000000000000:
  \t.quad\t4616189618054758400 (esc)
  .size\t.Lconst.loop_call_args.f64.4010000000000000, 8 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
