MOVBE stores retain protected field pointers for each integer width.
The address-only control still folds the displacement, as does an explicit
opt-out of the address prepass.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ llvm-as ${TESTDIR}/movbe_protected.ll -o /dev/null
  $ cg_test.py --check-regalloc --asm body ${TESTDIR}/movbe_protected.ll
  store16:
  \t.cfi_startproc (esc)
  \tleaq\t248(%rdi), %rax (esc)
  \tmovbew\t%si, (%rax) (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  store32:
  \t.cfi_startproc (esc)
  \tleaq\t248(%rdi), %rax (esc)
  \tmovbel\t%esi, (%rax) (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  store64:
  \t.cfi_startproc (esc)
  \tleaq\t248(%rdi), %rax (esc)
  \tmovbeq\t%rsi, (%rax) (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  unprotected:
  \t.cfi_startproc (esc)
  \tmovbel\t%esi, 248(%rdi) (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  .ident\t"lindwurm 0.1.0" (esc)
  .section\t.note.GNU-stack,"",@progbits (esc)
  $ cg_test.py --no-x86-isel-am-protect --asm body ${TESTDIR}/movbe_protected.ll > unprotected.s
  $ grep 'movbe' unprotected.s
  \tmovbew\t%si, 248(%rdi) (esc)
  \tmovbel\t%esi, 248(%rdi) (esc)
  \tmovbeq\t%rsi, 248(%rdi) (esc)
  \tmovbel\t%esi, 248(%rdi) (esc)
