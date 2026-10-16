Keep: LLVM strength reduction and final counter/exit register flow.

  $ PATH=${TESTDIR}/../../..:$PATH

Counter rewrites must preserve the value used by the body and exit test.
Fib starts RBX at n+1, calls fib(RBX-3), then decrements and compares against
3: the last recursive argument is 0, and the result includes the final +1.
The small-input path returns 1 without entering the loop.

  $ cg_test.py -o induction.s ${TESTDIR}/induction.ll
  $ sed -n '/^fib:/,/^\.Lfunc_end/p' induction.s
  fib:
  \t.cfi_startproc (esc)
  \tcmpq\t$2, %rdi (esc)
  \tjb\t.LBB0_4 (esc)
  \tpushq\t%r15 (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_offset %r15, -16 (esc)
  \tpushq\t%rbx (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \t.cfi_offset %rbx, -24 (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \tleaq\t1(%rdi), %rbx (esc)
  \txorl\t%r15d, %r15d (esc)
  \t.p2align\t4 (esc)
  .LBB0_2:
  \tleaq\t-3(%rbx), %rdi (esc)
  \tcallq\tfib@PLT (esc)
  \taddq\t%rax, %r15 (esc)
  \tdecq\t%rbx (esc)
  \tcmpq\t$3, %rbx (esc)
  \tjae\t.LBB0_2 (esc)
  \tleaq\t1(%r15), %rax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \tpopq\t%rbx (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tpopq\t%r15 (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tretq (esc)
  .LBB0_4:
  \t.cfi_restore %r15 (esc)
  \t.cfi_restore %rbx (esc)
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end0:

The 32-bit step starts at start+3 and adds the old counter before subtracting
3. The signed test and final multiply use that same old counter, including
when the loop exits on its first iteration.

  $ sed -n '/^steps:/,/^\.Lfunc_end/p' induction.s
  steps:
  \t.cfi_startproc (esc)
  \taddl\t$3, %edi (esc)
  \txorl\t%eax, %eax (esc)
  \t.p2align\t4 (esc)
  .LBB1_1:
  \tleal\t-3(%rdi,%rax), %eax (esc)
  \tsubl\t$3, %edi (esc)
  \tcmpl\t$4, %edi (esc)
  \tjge\t.LBB1_1 (esc)
  \timull\t$1000, %edi, %edi (esc)
  \taddl\t%edi, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:

Starting at INT_MAX and adding 1 wraps to INT_MIN in ECX. The exit keeps ECX
as the matched value and derives the inclusive trip count from the prior EAX;
for n=INT_MIN+2 this is three iterations, not two.

  $ sed -n '/^wraps:/,/^\.Lfunc_end/p' induction.s
  wraps:
  \t.cfi_startproc (esc)
  \tmovl\t$2147483647, %eax (esc)
  \tjmp\t.LBB2_2 (esc)
  \t.p2align\t4 (esc)
  .LBB2_1:
  \tmovq\t%rcx, %rax (esc)
  .LBB2_2:
  \tleal\t1(%rax), %ecx (esc)
  \tcmpl\t%ecx, %edi (esc)
  \tjne\t.LBB2_1 (esc)
  \tsubl\t$2147483646, %eax (esc)
  \timull\t$1000, %eax, %eax (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:

Both entries initialize the matching counter and accumulator: (a,0) for true,
(b,1) for false. Subtracting 2 before the loop balances its top-of-loop +2,
and the unsigned comparison includes the first value greater than 100.

  $ sed -n '/^two_entries:/,/^\.Lfunc_end/p' induction.s
  two_entries:
  \t.cfi_startproc (esc)
  \tmovl\t$1, %eax (esc)
  \ttestb\t$1, %dl (esc)
  \tje\t.LBB3_2 (esc)
  \txorl\t%eax, %eax (esc)
  \tmovq\t%rdi, %rsi (esc)
  .LBB3_2:
  \tsubq\t$2, %rsi (esc)
  \t.p2align\t4 (esc)
  .LBB3_3:
  \tleaq\t2(%rsi,%rax), %rax (esc)
  \taddq\t$2, %rsi (esc)
  \tcmpq\t$100, %rsi (esc)
  \tjbe\t.LBB3_3 (esc)
  \tretq (esc)
  .Lfunc_end3:

The remaining-count value is 32-bit n-i, zero-extended for multiplication.
Each term uses the current i before incrementing it; the backedge compares
the updated 64-bit i against zero-extended n.

  $ sed -n '/^left:/,/^\.Lfunc_end/p' induction.s
  left:
  \t.cfi_startproc (esc)
  \tmovl\t%edi, %eax (esc)
  \tsubl\t%esi, %edi (esc)
  \tmovq\t%rax, %rcx (esc)
  \txorl\t%eax, %eax (esc)
  \t.p2align\t4 (esc)
  .LBB4_1:
  \tmovq\t%rdi, %rdx (esc)
  \timulq\t%rsi, %rdx (esc)
  \taddq\t%rdx, %rax (esc)
  \tincq\t%rsi (esc)
  \tmovq\t%rsi, %rdx (esc)
  \tdecl\t%edi (esc)
  \tsubq\t%rcx, %rdx (esc)
  \tjne\t.LBB4_1 (esc)
  \tretq (esc)
  .Lfunc_end4:
