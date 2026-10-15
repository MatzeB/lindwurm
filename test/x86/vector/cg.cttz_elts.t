`llvm.experimental.cttz.elts` is the number of the first set lane of a
mask, or the number of lanes if none is set. Scalar vector legalization
makes it a chain of selects from the last lane to the first
(isel/vector_legalize.py): each lane's compare picks its number over the
later lanes' result.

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
