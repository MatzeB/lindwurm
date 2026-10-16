Strength reduction hoists what a loop does not vary out of every enclosing
loop, to its preheader (isel/lsr_expand.py). The loop analysis also calls an
irreducible cycle a loop; here the cycle around the inner loop is entered
at its header through pre and, from the entry, at back, so pre does not
dominate the loop. The expander moves code out of natural loops only, whose
header dominates all their blocks: the loop's base + 64 stays in reach of
its uses, folded into the store's address. Hoisting it into pre failed the
dominance check after llvm2mir (SPASS).

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o hoist.s ${TESTDIR}/irreducible_hoist.ll
  $ grep -vE '^\s*\.(text|globl|p2align|type|size|section)' hoist.s
  fill:
  \t.cfi_startproc (esc)
  \ttestb\t$1, %dl (esc)
  \tje\t.LBB0_3 (esc)
  .LBB0_1:
  \txorl\t%eax, %eax (esc)
  .LBB0_2:
  \tmovl\t$0, 64(%rdi,%rax,4) (esc)
  \tincq\t%rax (esc)
  \tcmpq\t%rax, %rsi (esc)
  \tjne\t.LBB0_2 (esc)
  .LBB0_3:
  \tmovzbl\t(%rcx), %eax (esc)
  \ttestb\t%al, %al (esc)
  \tjne\t.LBB0_1 (esc)
  \tretq (esc)
  .Lfunc_end0:
  \t.cfi_endproc (esc)
