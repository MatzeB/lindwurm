  $ PATH=${TESTDIR}/../../..:$PATH

Nested loops over linked records with rare error calls. The inner loop's
arguments arrive in the registers of values that stay live and have to
take other registers; the outer record is only needed after the inner loop.

  $ cg_test.py ${TESTDIR}/regalloc_nested_lookup.ll
  .text
  .globl\tnested_lookup (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnested_lookup,@function (esc)
  nested_lookup:
  \ttestq\t%rsi, %rsi (esc)
  \tje\t.LBB0_2 (esc)
  \tpushq\t%r15 (esc)
  \tpushq\t%r14 (esc)
  \tpushq\t%r12 (esc)
  \tpushq\t%rbx (esc)
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rsi, %r15 (esc)
  \tmovq\t%rdi, %r14 (esc)
  \tjmp\t.LBB0_5 (esc)
  .LBB0_2:
  \txorl\t%eax, %eax (esc)
  \tretq (esc)
  \t.p2align\t4 (esc)
  .LBB0_3:
  \tmovq\t(%rsp), %r15 (esc)
  .LBB0_4:
  \tmovq\t16(%r15), %r15 (esc)
  \ttestq\t%r15, %r15 (esc)
  \tje\t.LBB0_14 (esc)
  .LBB0_5:
  \tcmpw\t$1, 2(%r15) (esc)
  \tje\t.LBB0_7 (esc)
  \tleaq\t.Lmsg1(%rip), %rdi (esc)
  \tmovq\t%r15, %rsi (esc)
  \tcallq\terr@PLT (esc)
  .LBB0_7:
  \tmovq\t8(%r15), %rbx (esc)
  \tmovq\t8(%rbx), %r12 (esc)
  \ttestq\t%r12, %r12 (esc)
  \tje\t.LBB0_4 (esc)
  \tmovq\t%r15, (%rsp) (esc)
  \tmovq\t%rbx, %r15 (esc)
  \tjmp\t.LBB0_10 (esc)
  \t.p2align\t4 (esc)
  .LBB0_9:
  \tmovq\t16(%r12), %r12 (esc)
  \ttestq\t%r12, %r12 (esc)
  \tje\t.LBB0_3 (esc)
  .LBB0_10:
  \tmovq\t16(%rbx), %rbx (esc)
  \tcmpw\t$1, 2(%r12) (esc)
  \tje\t.LBB0_12 (esc)
  \tleaq\t.Lmsg2(%rip), %rdi (esc)
  \tmovq\t%r15, %rsi (esc)
  \tcallq\terr@PLT (esc)
  .LBB0_12:
  \tcmpq\t%r14, 8(%r12) (esc)
  \tjne\t.LBB0_9 (esc)
  \tmovq\t%rbx, %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tpopq\t%rbx (esc)
  \tpopq\t%r12 (esc)
  \tpopq\t%r14 (esc)
  \tpopq\t%r15 (esc)
  \tretq (esc)
  .LBB0_14:
  \taddq\t$8, %rsp (esc)
  \tpopq\t%rbx (esc)
  \tpopq\t%r12 (esc)
  \tpopq\t%r14 (esc)
  \tpopq\t%r15 (esc)
  \txorl\t%eax, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tnested_lookup, .Lfunc_end0-nested_lookup (esc)
  .section\t.rodata (esc)
  .type\t.Lmsg1,@object (esc)
  .Lmsg1:
  \t.asciz\t"bad" (esc)
  .size\t.Lmsg1, 4 (esc)
  .section\t.rodata (esc)
  .type\t.Lmsg2,@object (esc)
  .Lmsg2:
  \t.asciz\t"bad2" (esc)
  .size\t.Lmsg2, 5 (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
