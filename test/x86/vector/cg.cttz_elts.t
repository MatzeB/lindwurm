`llvm.experimental.cttz.elts` is the number of the first set lane of a
mask, or the number of lanes if none is set. It expands before vector
legalization as SelectionDAGBuilder expands it (isel/vector_intrinsics.py):
the lanes' numbers counted down from four, selected under the mask, and
their unsigned maximum subtracted from four.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o cttz.s ${TESTDIR}/cttz_elts.ll
  $ grep -vE '^\s*\.(text|globl|p2align|type|size|section)|^\.Lfunc_end' cttz.s
  find:
  \t.cfi_startproc (esc)
  \txorl\t%eax, %eax (esc)
  \tcmpl\t%esi, (%rdi) (esc)
  \tsete\t%al (esc)
  \tshlq\t$2, %rax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tcmpl\t%esi, 4(%rdi) (esc)
  \tsete\t%cl (esc)
  \tleaq\t(%rcx,%rcx,2), %rcx (esc)
  \tcmpq\t%rcx, %rax (esc)
  \tcmovaq\t%rax, %rcx (esc)
  \txorl\t%eax, %eax (esc)
  \tcmpl\t%esi, 8(%rdi) (esc)
  \tsete\t%al (esc)
  \txorl\t%edx, %edx (esc)
  \tcmpl\t%esi, 12(%rdi) (esc)
  \tleaq\t(%rax,%rax), %rax (esc)
  \tsete\t%dl (esc)
  \tcmpq\t%rax, %rcx (esc)
  \tcmovaq\t%rcx, %rax (esc)
  \tcmpq\t%rdx, %rax (esc)
  \tcmovaq\t%rax, %rdx (esc)
  \tmovl\t$4, %eax (esc)
  \tsubq\t%rdx, %rax (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
