Keep: final frame layout retains localized saves and no hot-loop pushes.

  $ PATH=${TESTDIR}/../../..:$PATH

The hot loop pushes nothing; the rare path with twelve live values stores
and restores the callee-saved registers it borrows. Each save precedes that
register's first overwrite, and the matching reload precedes the loop join.
The twelve source values at offsets 0..88 are stored in reverse order at
800..888, including the two spilled values. RDX retains the current element
for the hot loop's sum even when the rare path borrows all these registers:

  $ cg_test.py ${TESTDIR}/regalloc_loop_cold_pressure.ll
  .text
  .globl\tloop_cold_pressure (esc)
  .p2align\t4, 0x90 (esc)
  .type\tloop_cold_pressure,@function (esc)
  loop_cold_pressure:
  \t.cfi_startproc (esc)
  \tsubq\t$72, %rsp (esc)
  \t.cfi_def_cfa_offset 80 (esc)
  \txorl\t%eax, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tjmp\t.LBB0_5 (esc)
  .LBB0_1:
  \tcmpq\t$1, (%rdi) (esc)
  \tjne\t.LBB0_6 (esc)
  \tcmpq\t$2, 8(%rdi) (esc)
  \tjne\t.LBB0_6 (esc)
  \tcmpq\t$3, 16(%rdi) (esc)
  \tjne\t.LBB0_6 (esc)
  \tmovq\t88(%rdi), %r8 (esc)
  \tmovq\t(%rdi), %r9 (esc)
  \tmovq\t8(%rdi), %r10 (esc)
  \tmovq\t16(%rdi), %r11 (esc)
  \tmovq\t%rbx, (%rsp) (esc)
  \tmovq\t24(%rdi), %rbx (esc)
  \tmovq\t%r14, 8(%rsp) (esc)
  \tmovq\t32(%rdi), %r14 (esc)
  \tmovq\t%r15, 16(%rsp) (esc)
  \tmovq\t40(%rdi), %r15 (esc)
  \tmovq\t%r12, 24(%rsp) (esc)
  \tmovq\t48(%rdi), %r12 (esc)
  \tmovq\t%r13, 32(%rsp) (esc)
  \tmovq\t56(%rdi), %r13 (esc)
  \tmovq\t%rbp, 40(%rsp) (esc)
  \tmovq\t64(%rdi), %rbp (esc)
  \tmovq\t%r9, 48(%rsp) (esc)
  \tmovq\t72(%rdi), %r9 (esc)
  \tmovq\t%r10, 56(%rsp) (esc)
  \tmovq\t80(%rdi), %r10 (esc)
  \tmovq\t%r8, 800(%rdi) (esc)
  \tmovq\t%r10, 808(%rdi) (esc)
  \tmovq\t%r9, 816(%rdi) (esc)
  \tmovq\t%rbp, 824(%rdi) (esc)
  \tmovq\t%r13, 832(%rdi) (esc)
  \tmovq\t%r12, 840(%rdi) (esc)
  \tmovq\t%r15, 848(%rdi) (esc)
  \tmovq\t%r14, 856(%rdi) (esc)
  \tmovq\t%rbx, 864(%rdi) (esc)
  \tmovq\t%r11, 872(%rdi) (esc)
  \tmovq\t56(%rsp), %r8 (esc)
  \tmovq\t%r8, 880(%rdi) (esc)
  \tmovq\t48(%rsp), %r8 (esc)
  \tmovq\t%r8, 888(%rdi) (esc)
  \tmovq\t(%rsp), %rbx (esc)
  \tmovq\t40(%rsp), %rbp (esc)
  \tmovq\t24(%rsp), %r12 (esc)
  \tmovq\t32(%rsp), %r13 (esc)
  \tmovq\t8(%rsp), %r14 (esc)
  \tmovq\t16(%rsp), %r15 (esc)
  \tjmp\t.LBB0_6 (esc)
  \t.p2align\t4 (esc)
  .LBB0_5:
  \tmovq\t(%rdi,%rcx,8), %rdx (esc)
  \tcmpq\t$12345, %rdx (esc)
  \tje\t.LBB0_1 (esc)
  .LBB0_6:
  \taddq\t%rdx, %rax (esc)
  \tincq\t%rcx (esc)
  \tcmpq\t%rcx, %rsi (esc)
  \tjne\t.LBB0_5 (esc)
  \taddq\t$72, %rsp (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .Lfunc_end0:
  .size\tloop_cold_pressure, .Lfunc_end0-loop_cold_pressure (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
