  $ PATH=${TESTDIR}/..:$PATH

  $ cg_test.py -o - ${TESTDIR}/invoke_result_spill.ll
  .text
  .globl\tresult_spill (esc)
  .p2align\t4, 0x90 (esc)
  .type\tresult_spill,@function (esc)
  result_spill:
  \tsubq\t$24, %rsp (esc)
  \tmovq\t%rdi, %rax (esc)
  \txorl\t%edi, %edi (esc)
  \tmovq\t%rsi, (%rsp) (esc)
  \tcallq\t*%rax (esc)
  \tmovq\t%r14, 8(%rsp) (esc)
  \tmovq\t%rbx, 16(%rsp) (esc)
  \tmovq\t%rax, %r14 (esc)
  \tmovq\t(%rsp), %rbx (esc)
  \t.p2align\t4 (esc)
  .LBB0_2:
  \tcallq\t*%rbx (esc)
  \ttestb\t%al, %al (esc)
  \tje\t.LBB0_2 (esc)
  \tmovq\t%r14, %rdi (esc)
  \tcallq\t*%rbx (esc)
  \tmovq\t16(%rsp), %rbx (esc)
  \tmovq\t8(%rsp), %r14 (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .LBB0_4:
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tresult_spill, .Lfunc_end0-result_spill (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
