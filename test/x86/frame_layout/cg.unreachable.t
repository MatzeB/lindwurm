Keep: final UD2 emission and frame/return liveness across the whole pipeline.

`unreachable` becomes `ud2`, a terminator without an outgoing edge. Nothing is
live behind it: the trapping path restores no callee-saved register, keeps no
value across the call in front of it and does not tear down the frame.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/../../inputs/unreachable.ll
  .text
  .globl\tchecked (esc)
  .p2align\t4, 0x90 (esc)
  .type\tchecked,@function (esc)
  checked:
  \t.cfi_startproc (esc)
  \ttestl\t%edi, %edi (esc)
  \tjs\t.LBB0_2 (esc)
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  .LBB0_2:
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tcallq\tabort@PLT (esc)
  \tud2 (esc)
  .Lfunc_end0:
  .size\tchecked, .Lfunc_end0-checked (esc)
  \t.cfi_endproc (esc)
  .text
  .globl\tnever (esc)
  .p2align\t4, 0x90 (esc)
  .type\tnever,@function (esc)
  never:
  \t.cfi_startproc (esc)
  \tud2 (esc)
  .Lfunc_end1:
  .size\tnever, .Lfunc_end1-never (esc)
  \t.cfi_endproc (esc)
  .text
  .globl\tpressure (esc)
  .p2align\t4, 0x90 (esc)
  .type\tpressure,@function (esc)
  pressure:
  \t.cfi_startproc (esc)
  \tsubq\t$40, %rsp (esc)
  \t.cfi_def_cfa_offset 48 (esc)
  \tmovq\t%rdx, (%rsp) (esc)
  \tmovq\t%rsi, 8(%rsp) (esc)
  \tcallq\tnext@PLT (esc)
  \ttestl\t%eax, %eax (esc)
  \tje\t.LBB2_4 (esc)
  \tmovq\t%r15, 24(%rsp) (esc)
  \t.cfi_offset %r15, -24 (esc)
  \tmovq\t%r14, 16(%rsp) (esc)
  \t.cfi_offset %r14, -32 (esc)
  \tmovq\t%rax, %rdi (esc)
  \tmovq\t8(%rsp), %r15 (esc)
  \tmovq\t(%rsp), %r14 (esc)
  \t.p2align\t4 (esc)
  .LBB2_2:
  \tcallq\tnext@PLT (esc)
  \tleal\t(%rax,%r15), %ecx (esc)
  \tmovq\t%rax, %rdi (esc)
  \tcmpl\t%r14d, %ecx (esc)
  \tjne\t.LBB2_2 (esc)
  \tmovq\t%rcx, %rax (esc)
  \tmovq\t16(%rsp), %r14 (esc)
  \tmovq\t24(%rsp), %r15 (esc)
  \taddq\t$40, %rsp (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .LBB2_4:
  \t.cfi_def_cfa_offset 48 (esc)
  \t.cfi_restore %r15 (esc)
  \t.cfi_restore %r14 (esc)
  \tcallq\tabort@PLT (esc)
  \tud2 (esc)
  .Lfunc_end2:
  .size\tpressure, .Lfunc_end2-pressure (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
