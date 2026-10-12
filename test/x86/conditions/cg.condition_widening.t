Keep the loop labels and backedges: the SETcc destination is cleared on
every iteration before the comparison, and signed word loads retain their
sign both in the comparison and the final word store.

A comparison result read wider than a byte goes into a register zeroed in
front of the comparison, as LLVM's X86FixupSetCC does before allocation,
rather than `setcc` and `movzbl` (x86/setcc.py). A narrow load whose users
sign-extend it loads sign-extended (x86/isel).

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o widening.s ${TESTDIR}/condition_widening.ll
  $ sed -n '/^[a-z].*:/,/^\.Lfunc_end/p' widening.s
  shifted:
  \txorl\t%eax, %eax (esc)
  \tcmpq\t%rsi, %rdi (esc)
  \tsete\t%al (esc)
  \tshlq\t$6, %rax (esc)
  \tretq (esc)
  .Lfunc_end0:
  negated:
  \txorl\t%eax, %eax (esc)
  \tcmpl\t$1, %edi (esc)
  \tadcl\t$-1, %eax (esc)
  \tretq (esc)
  .Lfunc_end1:
  two:
  \txorl\t%eax, %eax (esc)
  \tcmpl\t%esi, %edi (esc)
  \tsetl\t%al (esc)
  \txorl\t%ecx, %ecx (esc)
  \tcmpl\t%edx, %esi (esc)
  \tsetg\t%cl (esc)
  \taddl\t%ecx, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  in_loop:
  \txorl\t%eax, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \t.p2align\t4 (esc)
  .LBB3_1:
  \tmovslq\t%ecx, %rdx (esc)
  \txorl\t%r8d, %r8d (esc)
  \tcmpl\t$5, (%rdi,%rdx,4) (esc)
  \tsetg\t%r8b (esc)
  \taddl\t%r8d, %eax (esc)
  \tincl\t%ecx (esc)
  \tcmpl\t%ecx, %esi (esc)
  \tjne\t.LBB3_1 (esc)
  \tretq (esc)
  .Lfunc_end3:
  count_below_wide:
  \tmovswl\t(%rsi), %esi (esc)
  \txorl\t%eax, %eax (esc)
  \txorl\t%ecx, %ecx (esc)
  \t.p2align\t4 (esc)
  .LBB4_1:
  \tmovslq\t%ecx, %r8 (esc)
  \txorl\t%r9d, %r9d (esc)
  \tcmpl\t%esi, (%rdi,%r8,4) (esc)
  \tsetl\t%r9b (esc)
  \taddl\t%r9d, %eax (esc)
  \tincl\t%ecx (esc)
  \tcmpl\t%edx, %ecx (esc)
  \tjb\t.LBB4_1 (esc)
  \tmovw\t%si, (%rdi) (esc)
  \tretq (esc)
  .Lfunc_end4:
