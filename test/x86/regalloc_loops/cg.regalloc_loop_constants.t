Keep: final frame bypass/restoration and allocation/edge-hoisting interact.

  $ PATH=${TESTDIR}/../../..:$PATH

The switch masks 244 (states 2,4,5,6,7) and 3 (states 0,1) must survive every
indirect call in preserved registers. The unsigned range check rejects states
outside 0..7 before BT; state 3 supplies the payload while 0 and 1 supply
null. R15 carries the tag across the call before the store to last_tag.

Both the loaded link and the call result feed the next iteration through
RAX. Null input bypasses the frame; null next and out-of-range states restore
all three saved registers before returning.

  $ cg_test.py -o loop.s ${TESTDIR}/regalloc_loop_constants.ll
  $ sed -n '/^walk:/,/^\.Lfunc_end/p' loop.s
  walk:
  \t.cfi_startproc (esc)
  \tpushq\t%r14 (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_offset %r14, -16 (esc)
  \tpushq\t%rbx (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \t.cfi_offset %rbx, -24 (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \ttestq\t%rdi, %rdi (esc)
  \tje\t.LBB0_10 (esc)
  \tmovq\t%r15, (%rsp) (esc)
  \t.cfi_offset %r15, -32 (esc)
  \tmovl\t$244, %ebx (esc)
  \tmovl\t$3, %r14d (esc)
  \tmovq\t%rdi, %rax (esc)
  \tjmp\t.LBB0_8 (esc)
  \t.p2align\t4 (esc)
  .LBB0_2:
  \txorl\t%edi, %edi (esc)
  \tbtl\t%ecx, %r14d (esc)
  \tjb\t.LBB0_4 (esc)
  \tmovq\t16(%rax), %rdi (esc)
  .LBB0_4:
  \tmovq\t32(%rax), %r15 (esc)
  \tmovq\t%rax, %rsi (esc)
  \tcallq\t*24(%rax) (esc)
  \tmovq\t%r15, last_tag(%rip) (esc)
  \tjmp\t.LBB0_7 (esc)
  \t.p2align\t4 (esc)
  .LBB0_5:
  \tbtl\t%ecx, %ebx (esc)
  \tjae\t.LBB0_2 (esc)
  \tmovq\t(%rax), %rax (esc)
  .LBB0_7:
  \ttestq\t%rax, %rax (esc)
  \tje\t.LBB0_9 (esc)
  .LBB0_8:
  \tmovl\t8(%rax), %ecx (esc)
  \tcmpl\t$7, %ecx (esc)
  \tjbe\t.LBB0_5 (esc)
  .LBB0_9:
  \tmovq\t(%rsp), %r15 (esc)
  .LBB0_10:
  \t.cfi_restore %r15 (esc)
  \tpopq\t%rax (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \tpopq\t%rbx (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_restore %rbx (esc)
  \tpopq\t%r14 (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \t.cfi_restore %r14 (esc)
  \tretq (esc)
  .Lfunc_end0:
