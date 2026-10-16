Keep: whole-program recursive calls, loop joins and final register/stack flow.

  $ PATH=${TESTDIR}/../../..:$PATH

Recursive pointer results and loop-carried totals must survive calls. Main
keeps the tree pointer across item_check for delete_tree, adds the 64-bit
check to the total, and visits depths 4,6,... through the requested bound.
The default bound is 12; an explicit bound below 4 prints a zero total.

  $ cg_test.py -o binarytrees.s ${TESTDIR}/binarytrees.ll
  $ sed -n '/^main:/,/^\.Lfunc_end/p' binarytrees.s
  main:
  \t.cfi_startproc (esc)
  \tpushq\t%r15 (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_offset %r15, -16 (esc)
  \tpushq\t%r14 (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \t.cfi_offset %r14, -24 (esc)
  \tpushq\t%r13 (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \t.cfi_offset %r13, -32 (esc)
  \tsubq\t$16, %rsp (esc)
  \t.cfi_def_cfa_offset 48 (esc)
  \tmovl\t$12, %ecx (esc)
  \tcmpl\t$2, %edi (esc)
  \tjne\t.LBB0_2 (esc)
  \tmovq\t8(%rsi), %rdi (esc)
  \tcallq\tatoi@PLT (esc)
  \tmovq\t%rax, %rcx (esc)
  \tcmpl\t$4, %eax (esc)
  \tjl\t.LBB0_5 (esc)
  .LBB0_2:
  \tmovl\t$4, %r15d (esc)
  \txorl\t%r14d, %r14d (esc)
  \tmovq\t%rcx, %r13 (esc)
  \t.p2align\t4 (esc)
  .LBB0_3:
  \tmovq\t%r15, %rdi (esc)
  \tcallq\tbottom_up_tree (esc)
  \tmovq\t%rax, %rdi (esc)
  \tmovq\t%rax, (%rsp) (esc)
  \tcallq\titem_check (esc)
  \taddq\t%rax, %r14 (esc)
  \tmovq\t(%rsp), %rdi (esc)
  \tcallq\tdelete_tree (esc)
  \taddl\t$2, %r15d (esc)
  \tcmpl\t%r13d, %r15d (esc)
  \tjle\t.LBB0_3 (esc)
  .LBB0_4:
  \tleaq\t.L.str(%rip), %rdi (esc)
  \tmovq\t%r14, %rsi (esc)
  \txorl\t%eax, %eax (esc)
  \tcallq\tprintf@PLT (esc)
  \txorl\t%eax, %eax (esc)
  \taddq\t$16, %rsp (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \tpopq\t%r13 (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \t.cfi_restore %r13 (esc)
  \tpopq\t%r14 (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_restore %r14 (esc)
  \tpopq\t%r15 (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \t.cfi_restore %r15 (esc)
  \tretq (esc)
  .LBB0_5:
  \t.cfi_def_cfa_offset 48 (esc)
  \t.cfi_offset %r15, -16 (esc)
  \t.cfi_offset %r14, -24 (esc)
  \t.cfi_offset %r13, -32 (esc)
  \txorl\t%r14d, %r14d (esc)
  \tjmp\t.LBB0_4 (esc)
  .Lfunc_end0:

Each node has two 64-bit child pointers at offsets 0 and 8. Both null leaf
inputs and both recursive results must survive malloc and reach their own
stores; in particular, the second recursion must not overwrite the first.

  $ sed -n '/^bottom_up_tree:/,/^\.Lfunc_end/p' binarytrees.s
  bottom_up_tree:
  \t.cfi_startproc (esc)
  \tpushq\t%rbx (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_offset %rbx, -16 (esc)
  \tsubq\t$16, %rsp (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \ttestl\t%edi, %edi (esc)
  \tjg\t.LBB1_2 (esc)
  \txorl\t%eax, %eax (esc)
  \txorl\t%ebx, %ebx (esc)
  \tjmp\t.LBB1_3 (esc)
  .LBB1_2:
  \tleal\t-1(%rdi), %ebx (esc)
  \tmovq\t%rbx, %rdi (esc)
  \tcallq\tbottom_up_tree (esc)
  \tmovq\t%rbx, %rdi (esc)
  \tmovq\t%rax, %rbx (esc)
  \tcallq\tbottom_up_tree (esc)
  .LBB1_3:
  \tmovl\t$16, %edi (esc)
  \tmovq\t%rax, (%rsp) (esc)
  \tcallq\tmalloc@PLT (esc)
  \tmovq\t%rbx, (%rax) (esc)
  \tmovq\t(%rsp), %rcx (esc)
  \tmovq\t%rcx, 8(%rax) (esc)
  \taddq\t$16, %rsp (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tpopq\t%rbx (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \t.cfi_restore %rbx (esc)
  \tretq (esc)
  .Lfunc_end1:

A leaf counts as 1. Each loop iteration recursively counts the left child,
adds 1 for the current node, and advances to the right child; the final
right leaf contributes another 1. The pointer and 64-bit accumulator must
survive the recursive call in distinct preserved registers.

  $ sed -n '/^item_check:/,/^\.Lfunc_end/p' binarytrees.s
  item_check:
  \t.cfi_startproc (esc)
  \tmovq\t(%rdi), %rax (esc)
  \ttestq\t%rax, %rax (esc)
  \tje\t.LBB2_4 (esc)
  \tpushq\t%r15 (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_offset %r15, -16 (esc)
  \tpushq\t%r14 (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \t.cfi_offset %r14, -24 (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 32 (esc)
  \tmovq\t%rdi, %r14 (esc)
  \txorl\t%r15d, %r15d (esc)
  \tmovq\t%rax, %rdi (esc)
  \t.p2align\t4 (esc)
  .LBB2_2:
  \tcallq\titem_check (esc)
  \tleaq\t1(%r15,%rax), %r15 (esc)
  \tmovq\t8(%r14), %r14 (esc)
  \tmovq\t(%r14), %rdi (esc)
  \ttestq\t%rdi, %rdi (esc)
  \tjne\t.LBB2_2 (esc)
  \tleaq\t1(%r15), %rax (esc)
  \tpopq\t%rcx (esc)
  \t.cfi_def_cfa_offset 24 (esc)
  \tpopq\t%r14 (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \t.cfi_restore %r14 (esc)
  \tpopq\t%r15 (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \t.cfi_restore %r15 (esc)
  \tretq (esc)
  .LBB2_4:
  \tmovl\t$1, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:

Deletion keeps the original node across both child calls and passes that
node to free. Both paths restore RSP before the tail jump.

  $ sed -n '/^delete_tree:/,/^\.Lfunc_end/p' binarytrees.s
  delete_tree:
  \t.cfi_startproc (esc)
  \tpushq\t%rax (esc)
  \t.cfi_def_cfa_offset 16 (esc)
  \tmovq\t(%rdi), %rax (esc)
  \ttestq\t%rax, %rax (esc)
  \tjne\t.LBB3_2 (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tjmp\t.LBB3_3 (esc)
  .LBB3_2:
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t%rax, %rdi (esc)
  \tcallq\tdelete_tree (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tmovq\t8(%rax), %rdi (esc)
  \tcallq\tdelete_tree (esc)
  .LBB3_3:
  \tmovq\t(%rsp), %rdi (esc)
  \tpopq\t%rax (esc)
  \t.cfi_def_cfa_offset 8 (esc)
  \tjmp\tfree@PLT (esc)
  .Lfunc_end3:
