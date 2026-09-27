  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/struct_return.ll
  .text
  .globl\tcomplex_square (esc)
  .p2align\t4, 0x90 (esc)
  .type\tcomplex_square,@function (esc)
  complex_square:
  \tsubq\t$8, %rsp (esc)
  \tmovaps\t%xmm0, %xmm2 (esc)
  \tmovaps\t%xmm1, %xmm3 (esc)
  \tcallq\t__muldc3@PLT (esc)
  \taddsd\t%xmm1, %xmm0 (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tcomplex_square, .Lfunc_end0-complex_square (esc)
  .text
  .globl\tswap (esc)
  .p2align\t4, 0x90 (esc)
  .type\tswap,@function (esc)
  swap:
  \tmovq\t%rsi, %rax (esc)
  \tmovq\t%rdi, %rdx (esc)
  \tretq (esc)
  .Lfunc_end1:
  .size\tswap, .Lfunc_end1-swap (esc)
  .text
  .globl\tmixed (esc)
  .p2align\t4, 0x90 (esc)
  .type\tmixed,@function (esc)
  mixed:
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  .Lfunc_end2:
  .size\tmixed, .Lfunc_end2-mixed (esc)
  .text
  .globl\tzero (esc)
  .p2align\t4, 0x90 (esc)
  .type\tzero,@function (esc)
  zero:
  \txorl\t%eax, %eax (esc)
  \tmovq\t%rax, %xmm0 (esc)
  \tmovaps\t%xmm0, %xmm1 (esc)
  \tretq (esc)
  .Lfunc_end3:
  .size\tzero, .Lfunc_end3-zero (esc)
  .text
  .globl\tconstant (esc)
  .p2align\t4, 0x90 (esc)
  .type\tconstant,@function (esc)
  constant:
  \tmovl\t$7, %eax (esc)
  \txorl\t%edx, %edx (esc)
  \tretq (esc)
  .Lfunc_end4:
  .size\tconstant, .Lfunc_end4-constant (esc)
  .text
  .globl\tforward (esc)
  .p2align\t4, 0x90 (esc)
  .type\tforward,@function (esc)
  forward:
  \tjmp\tpair@PLT (esc)
  .Lfunc_end5:
  .size\tforward, .Lfunc_end5-forward (esc)
  .text
  .globl\tinvoke_pair (esc)
  .p2align\t4, 0x90 (esc)
  .type\tinvoke_pair,@function (esc)
  invoke_pair:
  \tsubq\t$8, %rsp (esc)
  \tcallq\tpair@PLT (esc)
  \tmovq\t%rdx, %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .LBB6_2:
  \txorl\t%eax, %eax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end6:
  .size\tinvoke_pair, .Lfunc_end6-invoke_pair (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
