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
  \ttestq\t%rdi, %rdi (esc)
  \tje\t.LBB0_2 (esc)
  \tpushq\t%r15 (esc)
  \tpushq\t%r14 (esc)
  \tpushq\t%rbx (esc)
  \tmovl\t$244, %ebx (esc)
  \tmovl\t$3, %r14d (esc)
  \tmovq\t%rdi, %rsi (esc)
  \tjmp\t.LBB0_9 (esc)
  .LBB0_2:
  \tretq (esc)
  \t.p2align\t4 (esc)
  .LBB0_3:
  \tmovq\t(%rsi), %rax (esc)
  \tjmp\t.LBB0_8 (esc)
  \t.p2align\t4 (esc)
  .LBB0_4:
  \tbtl\t%eax, %ebx (esc)
  \tjb\t.LBB0_3 (esc)
  \txorl\t%edi, %edi (esc)
  \tbtl\t%eax, %r14d (esc)
  \tjb\t.LBB0_7 (esc)
  \tmovq\t16(%rsi), %rdi (esc)
  .LBB0_7:
  \tmovq\t32(%rsi), %r15 (esc)
  \tcallq\t*24(%rsi) (esc)
  \tmovq\t%r15, last_tag(%rip) (esc)
  .LBB0_8:
  \tmovq\t%rax, %rsi (esc)
  \ttestq\t%rax, %rax (esc)
  \tje\t.LBB0_10 (esc)
  .LBB0_9:
  \tmovl\t8(%rsi), %eax (esc)
  \tcmpl\t$7, %eax (esc)
  \tjbe\t.LBB0_4 (esc)
  .LBB0_10:
  \tpopq\t%rbx (esc)
  \tpopq\t%r14 (esc)
  \tpopq\t%r15 (esc)
  \tretq (esc)
  .Lfunc_end0:
