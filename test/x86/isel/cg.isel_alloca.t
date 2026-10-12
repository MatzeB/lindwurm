Record every frame offset and call argument: distinct slots must stay
distinct, array and record fields must use their ABI offsets, and stack
alignment must hold after the prologue. Both branch returns reload the slot.

Fixed allocas remain live across calls, preserve distinct storage and ABI
alignment, and share the existing frame with spills. Lifetime markers emit no
calls and do not require materializing otherwise-unused stack addresses.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py -o alloca.s ${TESTDIR}/isel_alloca.ll

  $ sed -n '/^stack_.*:/,/^\.Lfunc_end/p' alloca.s
  stack_scalar:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t(%rsp), %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
  stack_distinct:
  \tsubq\t$24, %rsp (esc)
  \tmovq\t$17, (%rsp) (esc)
  \tmovq\t$29, 8(%rsp) (esc)
  \tleaq\t(%rsp), %rdi (esc)
  \tleaq\t8(%rsp), %rsi (esc)
  \tcallq\tcheck_two_slots@PLT (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end1:
  stack_array:
  \tsubq\t$40, %rsp (esc)
  \tmovq\t%rdi, 24(%rsp) (esc)
  \tleaq\t(%rsp), %rdi (esc)
  \tcallq\tfill_array@PLT (esc)
  \tmovq\t(%rsp), %rax (esc)
  \taddq\t24(%rsp), %rax (esc)
  \taddq\t$40, %rsp (esc)
  \tretq (esc)
  .Lfunc_end2:
  stack_record:
  \tsubq\t$24, %rsp (esc)
  \tleaq\t(%rsp), %rdi (esc)
  \tcallq\tfill_record@PLT (esc)
  \tmovq\t8(%rsp), %rax (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end3:
  stack_packed_record:
  \tsubq\t$24, %rsp (esc)
  \tleaq\t(%rsp), %rdi (esc)
  \tcallq\tfill_packed_record@PLT (esc)
  \tmovq\t1(%rsp), %rax (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end4:
  stack_alignment:
  \tsubq\t$8, %rsp (esc)
  \tleaq\t(%rsp), %rax (esc)
  \tandq\t$15, %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end5:
  stack_zero_alignment:
  \tsubq\t$8, %rsp (esc)
  \tleaq\t(%rsp), %rax (esc)
  \tandq\t$15, %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end6:
  stack_markers_only:
  \tretq (esc)
  .Lfunc_end7:
  stack_branch:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \ttestq\t%rdi, %rdi (esc)
  \tjs\t.LBB8_2 (esc)
  \tmovq\t(%rsp), %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .LBB8_2:
  \tmovq\t(%rsp), %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end8:
