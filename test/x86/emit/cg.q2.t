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
  \tsubq\t$40, %rsp (esc)
  \txorl\t%eax, %eax (esc)
  \tcmpl\t$1, %edi (esc)
  \tmovl\t$8, %ecx (esc)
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
  \tmovq\t%rbx, 16(%rsp) (esc)
  \tmovslq\t%ecx, %rdx (esc)
  \tleaq\t(,%rdx,4), %rdi (esc)
  \tmovq\t%rcx, (%rsp) (esc)
  \tcallq\tmalloc@PLT (esc)
  \tmovl\t$4294967295, (%rax) (esc)
  \tmovq\t(%rsp), %rcx (esc)
  \tleal\t-1(%rcx), %edx (esc)
  \tmovq\t%rdx, 24(%rsp) (esc)
  \txorl\t%edx, %edx (esc)
  \tmovq\t%rdx, 8(%rsp) (esc)
  \tmovq\t%rax, %rdi (esc)
  \txorl\t%eax, %eax (esc)
  \tjmp\t.LBB0_14 (esc)
  \t.p2align\t4 (esc)
  .LBB0_5:
  \tincl\t%edx (esc)
  \tcmpl\t%ecx, %edx (esc)
  \tje\t.LBB0_11 (esc)
  .LBB0_6:
  \tmovq\t%rsi, %r10 (esc)
  \txorl\t%r9d, %r9d (esc)
  \tjmp\t.LBB0_9 (esc)
  \t.p2align\t4 (esc)
  .LBB0_7:
  \tmovl\t(%rdi,%r9), %r11d (esc)
  \tmovq\t%rdx, %rbx (esc)
  \tsubl\t%r11d, %ebx (esc)
  \tje\t.LBB0_5 (esc)
  \tsubl\t%edx, %r11d (esc)
  \tcmovsl\t%ebx, %r11d (esc)
  \tdecl\t%r10d (esc)
  \taddq\t$4, %r9 (esc)
  \tcmpl\t%r10d, %r11d (esc)
  \tje\t.LBB0_5 (esc)
  .LBB0_9:
  \tcmpq\t%r9, %r8 (esc)
  \tjne\t.LBB0_7 (esc)
  \tmovl\t%edx, (%rdi,%rax,4) (esc)
  \tcmpl\t24(%rsp), %eax (esc)
  \tje\t.LBB0_13 (esc)
  \tjmp\t.LBB0_12 (esc)
  .LBB0_11:
  \tmovq\t%rcx, %rdx (esc)
  \tjmp\t.LBB0_15 (esc)
  \t.p2align\t4 (esc)
  .LBB0_12:
  \tmovslq\t%esi, %rax (esc)
  \tmovl\t$4294967295, (%rdi,%rax,4) (esc)
  \tmovq\t%rsi, %rax (esc)
  \tjmp\t.LBB0_16 (esc)
  \t.p2align\t4 (esc)
  .LBB0_13:
  \tmovq\t8(%rsp), %rax (esc)
  \tleal\t1(%rax), %ebx (esc)
  \tmovq\t%rbx, 8(%rsp) (esc)
  \tmovq\t24(%rsp), %rax (esc)
  \tjmp\t.LBB0_16 (esc)
  \t.p2align\t4 (esc)
  .LBB0_14:
  \tmovl\t(%rdi,%rax,4), %edx (esc)
  \tincl\t%edx (esc)
  \tleal\t1(%rax), %esi (esc)
  \tleaq\t(,%rax,4), %r8 (esc)
  \tcmpl\t%ecx, %edx (esc)
  \tjl\t.LBB0_6 (esc)
  .LBB0_15:
  \tmovl\t%edx, (%rdi,%rax,4) (esc)
  \tdecl\t%eax (esc)
  .LBB0_16:
  \ttestl\t%eax, %eax (esc)
  \tjns\t.LBB0_14 (esc)
  \tcallq\tfree@PLT (esc)
  \tleaq\t.L.str.1(%rip), %rdi (esc)
  \tmovq\t(%rsp), %rsi (esc)
  \tmovq\t8(%rsp), %rdx (esc)
  \txorl\t%eax, %eax (esc)
  \tcallq\tprintf@PLT (esc)
  \tmovq\t16(%rsp), %rbx (esc)
  .LBB0_18:
  \txorl\t%eax, %eax (esc)
  \taddq\t$40, %rsp (esc)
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
