Keep: whole-program control/value flow plus final data and function directives.

  $ PATH=${TESTDIR}/../../..:$PATH

The n-queens search keeps its board, row and solution count through the
nested loops. The default board size is 8, argc=2 parses a size, and other
argument counts print usage without entering the search.

In the conflict loop, subtracting the stored column first rejects equal
columns. The reverse subtraction and CMOVS form the absolute column distance,
which is compared against the decreasing row distance. A successful last-row
placement increments the solution count; exhaustion stores the column and
backs up one row. The signed row test stops after backtracking past row zero.
Record the whole function to retain the branch targets and register/stack
value flow through all of these joins.

  $ cg_test.py -o q2.s ${TESTDIR}/q2.ll
  $ sed -n '/^main:/,/^\.Lfunc_end/p' q2.s
  main:
  \t.cfi_startproc (esc)
  \tpushq\t%rbp (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_offset %rbp, -16 (esc)
  \tpushq\t%rbx (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \t.cfi_offset %rbx, -24 (esc)
  \tsubq\t$24, %rsp (esc)
  \t.cfi_def_cfa_offset 48 (esc)
  \txorl\t%eax, %eax (esc)
  \tmovl\t$8, %ecx (esc)
  \tcmpl\t$1, %edi (esc)
  \tje\t.LBB0_4 (esc)
  \tcmpl\t$2, %edi (esc)
  \tje\t.LBB0_3 (esc)
  \tleaq\t.L.str(%rip), %rsi (esc)
  \tleaq\t.L.str.2(%rip), %rdi (esc)
  \tcallq\tprintf@PLT (esc)
  \tjmp\t.LBB0_18 (esc)
  .LBB0_3:
  \tmovq\t8(%rsi), %rdi (esc)
  \tcallq\tatoi@PLT (esc)
  \tmovq\t%rax, %rcx (esc)
  .LBB0_4:
  \tmovq\t%r14, (%rsp) (esc)
  \t.cfi_offset %r14, -48 (esc)
  \tmovslq\t%ecx, %rdx (esc)
  \tleaq\t(,%rdx,4), %rdi (esc)
  \tmovq\t%rcx, 8(%rsp) (esc)
  \tcallq\tmalloc@PLT (esc)
  \tmovl\t$4294967295, (%rax) (esc)
  \tmovq\t8(%rsp), %rcx (esc)
  \tleal\t-1(%rcx), %edx (esc)
  \tmovq\t%rax, %rdi (esc)
  \tmovq\t%rdx, %rbx (esc)
  \txorl\t%eax, %eax (esc)
  \txorl\t%ebp, %ebp (esc)
  \t.p2align\t4 (esc)
  .LBB0_5:
  \tmovl\t(%rdi,%rax,4), %edx (esc)
  \tincl\t%edx (esc)
  \tleal\t1(%rax), %esi (esc)
  \tleaq\t(,%rax,4), %r8 (esc)
  \tcmpl\t%ecx, %edx (esc)
  \tjl\t.LBB0_9 (esc)
  .LBB0_6:
  \tmovl\t%edx, (%rdi,%rax,4) (esc)
  \tdecl\t%eax (esc)
  .LBB0_7:
  \ttestl\t%eax, %eax (esc)
  \tjns\t.LBB0_5 (esc)
  \tjmp\t.LBB0_17 (esc)
  \t.p2align\t4 (esc)
  .LBB0_8:
  \tincl\t%edx (esc)
  \tcmpl\t%ecx, %edx (esc)
  \tje\t.LBB0_13 (esc)
  .LBB0_9:
  \tmovq\t%rsi, %r10 (esc)
  \txorl\t%r9d, %r9d (esc)
  \t.p2align\t4 (esc)
  .LBB0_10:
  \tcmpq\t%r9, %r8 (esc)
  \tje\t.LBB0_14 (esc)
  \tmovl\t(%rdi,%r9), %r11d (esc)
  \tmovq\t%rdx, %r14 (esc)
  \tsubl\t%r11d, %r14d (esc)
  \tje\t.LBB0_8 (esc)
  \tsubl\t%edx, %r11d (esc)
  \tcmovsl\t%r14d, %r11d (esc)
  \tdecl\t%r10d (esc)
  \taddq\t$4, %r9 (esc)
  \tcmpl\t%r10d, %r11d (esc)
  \tje\t.LBB0_8 (esc)
  \tjmp\t.LBB0_10 (esc)
  .LBB0_13:
  \tmovq\t%rcx, %rdx (esc)
  \tjmp\t.LBB0_6 (esc)
  \t.p2align\t4 (esc)
  .LBB0_14:
  \tmovl\t%edx, (%rdi,%rax,4) (esc)
  \tcmpl\t%ebx, %eax (esc)
  \tje\t.LBB0_16 (esc)
  \tmovslq\t%esi, %rax (esc)
  \tmovl\t$4294967295, (%rdi,%rax,4) (esc)
  \tmovq\t%rsi, %rax (esc)
  \tjmp\t.LBB0_7 (esc)
  \t.p2align\t4 (esc)
  .LBB0_16:
  \tincl\t%ebp (esc)
  \tmovq\t%rbx, %rax (esc)
  \tjmp\t.LBB0_7 (esc)
  .LBB0_17:
  \tmovq\t%rcx, %rbx (esc)
  \tcallq\tfree@PLT (esc)
  \tleaq\t.L.str.1(%rip), %rdi (esc)
  \tmovq\t%rbx, %rsi (esc)
  \tmovq\t%rbp, %rdx (esc)
  \txorl\t%eax, %eax (esc)
  \tcallq\tprintf@PLT (esc)
  \tmovq\t(%rsp), %r14 (esc)
  .LBB0_18:
  \t.cfi_restore %r14 (esc)
  \txorl\t%eax, %eax (esc)
  \taddq\t$24, %rsp (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \tpopq\t%rbx (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_restore %rbx (esc)
  \tpopq\t%rbp (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \t.cfi_restore %rbp (esc)
  \tretq (esc)
  .Lfunc_end0:

ELF functions and private objects carry type and size metadata, and all three
strings are null-terminated, including the default usage name.

  $ grep -E '^\.(type|size)[[:space:]]+(main|\.L\.str),' q2.s
  .type\tmain,@function (esc)
  .size\tmain, .Lfunc_end0-main (esc)
  .type\t.L.str,@object (esc)
  .size\t.L.str, 7 (esc)
  $ grep -c '^[[:space:]]*\.asciz' q2.s
  3
