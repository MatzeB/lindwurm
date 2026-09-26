  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/invoke_result_spill.ll
  .text
  .globl\tresult_spill (esc)
  .p2align\t4, 0x90 (esc)
  .type\tresult_spill,@function (esc)
  result_spill:
  \tsubq\t$24, %rsp (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \txorl\t%edi, %edi (esc)
  \tmovq\t(%rsp), %rcx (esc)
  \tmovq\t%rsi, 8(%rsp) (esc)
  \tcallq\t*%rcx (esc)
  \tmovq\t%rax, 16(%rsp) (esc)
  \tjmp\t.LBB0_5 (esc)
  .LBB0_2:
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  \t.p2align\t4 (esc)
  .LBB0_4:
  \tmovq\t16(%rsp), %rax (esc)
  .LBB0_5:
  \tmovq\t8(%rsp), %rcx (esc)
  \tcallq\t*%rcx (esc)
  \ttestb\t%al, %al (esc)
  \tje\t.LBB0_4 (esc)
  \tmovq\t16(%rsp), %rdi (esc)
  \tmovq\t8(%rsp), %rax (esc)
  \tcallq\t*%rax (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tresult_spill, .Lfunc_end0-result_spill (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
