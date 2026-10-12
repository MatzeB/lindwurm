An extension takes a load whose other users read its low half, extensions
of extensions fold into one, and switches of up to three clusters compare
a selector extended as their tests need (isel/generic_rewrite.py,
isel/lower_switch.py).

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o folds.s ${TESTDIR}/extension_folds.ll
  $ grep -P '^\t|^[a-z_]+:' folds.s | grep -vP '^\t\.'
  load_and_index:
  \tmovslq\t(%rdi), %rdi (esc)
  \tmovb\t$0, (%rsi,%rdi) (esc)
  \tleal\t(%rdi,%rdx), %eax (esc)
  \tretq (esc)
  extension_chain:
  \tmovsbq\t(%rdi), %rax (esc)
  \tretq (esc)
  truncated_extension:
  \tmovsbl\t%dil, %eax (esc)
  \tretq (esc)
  tag:
  \tmovzwl\t(%rdi), %edi (esc)
  \tleal\t-3(%rdi), %eax (esc)
  \tcmpl\t$1, %eax (esc)
  \tjbe\t.LBB3_3 (esc)
  \tcmpl\t$1, %edi (esc)
  \tje\t.LBB3_4 (esc)
  \tjmp\tc@PLT (esc)
  \tjmp\ta@PLT (esc)
  \tjmp\tb@PLT (esc)
  around_zero:
  \tmovsbl\t(%rdi), %edi (esc)
  \tleal\t1(%rdi), %eax (esc)
  \tcmpl\t$1, %eax (esc)
  \tjbe\t.LBB4_3 (esc)
  \tcmpl\t$9, %edi (esc)
  \tje\t.LBB4_4 (esc)
  \tjmp\tc@PLT (esc)
  \tjmp\ta@PLT (esc)
  \tjmp\tb@PLT (esc)

The results agree with llc's build of the same functions:

  $ cg_test.py -o check.s ${TESTDIR}/extension_folds_check.ll
  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null; then
  >   cc -w -o folds folds.s check.s && ./folds
  > fi
  13
  -280375465082881
  -100
  -7
  334874791728
