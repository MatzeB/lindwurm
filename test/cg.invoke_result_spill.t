  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/invoke_result_spill.ll
  .text
  .globl\tresult_spill (esc)
  .p2align\t4, 0x90 (esc)
  .type\tresult_spill,@function (esc)
  result_spill:
  \tpushq\t%rbx (esc)
  \tsubq\t$16, %rsp (esc)
  \tmovq\t%rsi, %rbx (esc)
  \tmovq\t%rdi, %rax (esc)
  \txorl\t%edi, %edi (esc)
  \tcallq\t*%rax (esc)
  \tmovq\t%rax, (%rsp) (esc)
  \t.p2align\t4 (esc)
  .LBB0_2:
  \tcallq\t*%rbx (esc)
  \ttestb\t%al, %al (esc)
  \tje\t.LBB0_2 (esc)
  \tmovq\t(%rsp), %rdi (esc)
  \tcallq\t*%rbx (esc)
  \taddq\t$16, %rsp (esc)
  \tpopq\t%rbx (esc)
  \tretq (esc)
  .LBB0_4:
  \taddq\t$16, %rsp (esc)
  \tpopq\t%rbx (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tresult_spill, .Lfunc_end0-result_spill (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
