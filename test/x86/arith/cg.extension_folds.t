Retain branch destinations: the zero-extended word switch selects a for
3..4 and b for 1; the signed byte switch selects a for -1..0 and b for 9.
Negative indices must retain MOVSLQ before the byte store.

An extension takes a load whose other users read its low half, extensions
of extensions fold into one, and switches of up to three clusters compare
a selector extended as their tests need (isel/generic_rewrite.py,
isel/lower_switch.py).

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o folds.s ${TESTDIR}/extension_folds.ll
  $ sed -n '/^[a-z].*:/,/^\.Lfunc_end/p' folds.s
  load_and_index:
  \tmovslq\t(%rdi), %rdi (esc)
  \tmovb\t$0, (%rsi,%rdi) (esc)
  \tleal\t(%rdi,%rdx), %eax (esc)
  \tretq (esc)
  .Lfunc_end0:
  extension_chain:
  \tmovsbq\t(%rdi), %rax (esc)
  \tretq (esc)
  .Lfunc_end1:
  truncated_extension:
  \tmovsbl\t%dil, %eax (esc)
  \tretq (esc)
  .Lfunc_end2:
  tag:
  \tmovzwl\t(%rdi), %edi (esc)
  \tleal\t-3(%rdi), %eax (esc)
  \tcmpl\t$1, %eax (esc)
  \tjbe\t.LBB3_3 (esc)
  \tcmpl\t$1, %edi (esc)
  \tje\t.LBB3_4 (esc)
  \tjmp\tc@PLT (esc)
  .LBB3_3:
  \tjmp\ta@PLT (esc)
  .LBB3_4:
  \tjmp\tb@PLT (esc)
  .Lfunc_end3:
  around_zero:
  \tmovsbl\t(%rdi), %edi (esc)
  \tleal\t1(%rdi), %eax (esc)
  \tcmpl\t$1, %eax (esc)
  \tjbe\t.LBB4_3 (esc)
  \tcmpl\t$9, %edi (esc)
  \tje\t.LBB4_4 (esc)
  \tjmp\tc@PLT (esc)
  .LBB4_3:
  \tjmp\ta@PLT (esc)
  .LBB4_4:
  \tjmp\tb@PLT (esc)
  .Lfunc_end4:
