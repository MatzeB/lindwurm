`llvm.experimental.cttz.elts` is the number of the first set lane of a
mask, or the number of lanes if none is set. Scalar vector legalization
makes it a chain of selects from the last lane to the first
(isel/vector_legalize.py): each lane's compare picks its number over the
later lanes' result. TSVC's searches then read that lane: an
`extractelement` at a variable index selects each lane where the index is
its number.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o cttz.s ${TESTDIR}/cttz_elts.ll
  $ grep -vE '^\s*\.(text|globl|p2align|type|size|section)|^\.Lfunc_end' cttz.s
  find:
  \txorl\t%eax, %eax (esc)
  \tcmpl\t%esi, 12(%rdi) (esc)
  \tsetne\t%al (esc)
  \taddq\t$3, %rax (esc)
  \tcmpl\t%esi, 8(%rdi) (esc)
  \tmovl\t$2, %ecx (esc)
  \tcmoveq\t%rcx, %rax (esc)
  \tcmpl\t%esi, 4(%rdi) (esc)
  \tmovl\t$1, %ecx (esc)
  \tcmoveq\t%rcx, %rax (esc)
  \txorl\t%ecx, %ecx (esc)
  \tcmpl\t%esi, (%rdi) (esc)
  \tcmoveq\t%rcx, %rax (esc)
  \tretq (esc)
  first_above:
  \tmovsd\t24(%rdi), %xmm1 (esc)
  \tmovq\t%xmm1, %rax (esc)
  \tmovsd\t16(%rdi), %xmm2 (esc)
  \tmovq\t%xmm2, %rcx (esc)
  \txorl\t%edx, %edx (esc)
  \tucomisd\t%xmm0, %xmm1 (esc)
  \tsetbe\t%dl (esc)
  \taddq\t$3, %rdx (esc)
  \tmovl\t$2, %esi (esc)
  \tucomisd\t%xmm0, %xmm2 (esc)
  \tcmovaq\t%rsi, %rdx (esc)
  \tmovl\t$1, %esi (esc)
  \tmovsd\t8(%rdi), %xmm1 (esc)
  \tucomisd\t%xmm0, %xmm1 (esc)
  \tcmovaq\t%rsi, %rdx (esc)
  \txorl\t%esi, %esi (esc)
  \tmovsd\t(%rdi), %xmm2 (esc)
  \tucomisd\t%xmm0, %xmm2 (esc)
  \tcmovaq\t%rsi, %rdx (esc)
  \tcmpq\t$2, %rdx (esc)
  \tcmoveq\t%rcx, %rax (esc)
  \tmovq\t%rax, %xmm0 (esc)
  \tmovq\t%xmm0, %rax (esc)
  \tmovq\t%xmm1, %rcx (esc)
  \tcmpq\t$1, %rdx (esc)
  \tcmoveq\t%rcx, %rax (esc)
  \tmovq\t%rax, %xmm0 (esc)
  \tmovq\t%xmm0, %rax (esc)
  \tmovq\t%xmm2, %rcx (esc)
  \ttestq\t%rdx, %rdx (esc)
  \tcmoveq\t%rcx, %rax (esc)
  \tmovq\t%rax, %xmm0 (esc)
  \tretq (esc)
