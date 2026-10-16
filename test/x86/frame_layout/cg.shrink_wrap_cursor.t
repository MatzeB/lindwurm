Keep: shrink wrapping, allocation and epilogue placement on fast/slow paths.

The entry comparison uses the incoming argument directly. Only the slow path
allocates the out-parameter and spill slots; all its exits restore the frame.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/shrink_wrap_cursor.ll
  .text
  .globl\tsqlite3VdbeCursorMoveto (esc)
  .p2align\t4, 0x90 (esc)
  .type\tsqlite3VdbeCursorMoveto,@function (esc)
  sqlite3VdbeCursorMoveto:
  \t.cfi_startproc (esc)
  \txorl\t%ecx, %ecx (esc)
  \tcmpb\t$0, 39(%rdi) (esc)
  \tje\t.LBB0_3 (esc)
  \tsubq\t$24, %rsp (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \tmovq\t(%rdi), %rax (esc)
  \tmovq\t48(%rdi), %rdx (esc)
  \tleaq\t(%rsp), %r8 (esc)
  \tmovq\t%rdi, 8(%rsp) (esc)
  \tmovq\t%rax, %rdi (esc)
  \txorl\t%esi, %esi (esc)
  \tcallq\tsqlite3BtreeMoveto@PLT (esc)
  \ttestl\t%eax, %eax (esc)
  \tje\t.LBB0_4 (esc)
  \taddq\t$24, %rsp (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .LBB0_3:
  \txorl\t%eax, %eax (esc)
  \tretq (esc)
  .LBB0_4:
  \t.cfi_def_cfa_offset 32 (esc)
  \tmovq\t8(%rsp), %rax (esc)
  \tmovq\t88(%rax), %rcx (esc)
  \tmovb\t$0, (%rcx) (esc)
  \tmovq\t48(%rax), %rcx (esc)
  \tmovq\t%rcx, 16(%rax) (esc)
  \tmovl\t(%rsp), %ecx (esc)
  \ttestl\t%ecx, %ecx (esc)
  \tsete\t33(%rax) (esc)
  \tjs\t.LBB0_6 (esc)
  .LBB0_5:
  \tmovb\t$0, 39(%rax) (esc)
  \tmovl\t$0, 136(%rax) (esc)
  \txorl\t%eax, %eax (esc)
  \taddq\t$24, %rsp (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .LBB0_6:
  \t.cfi_def_cfa_offset 32 (esc)
  \tmovq\t(%rax), %rdi (esc)
  \tleaq\t(%rsp), %rsi (esc)
  \tcallq\tsqlite3BtreeNext@PLT (esc)
  \ttestl\t%eax, %eax (esc)
  \tje\t.LBB0_8 (esc)
  \taddq\t$24, %rsp (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .LBB0_8:
  \t.cfi_def_cfa_offset 32 (esc)
  \tmovq\t8(%rsp), %rax (esc)
  \tjmp\t.LBB0_5 (esc)
  .Lfunc_end0:
  .size\tsqlite3VdbeCursorMoveto, .Lfunc_end0-sqlite3VdbeCursorMoveto (esc)
  \t.cfi_endproc (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
