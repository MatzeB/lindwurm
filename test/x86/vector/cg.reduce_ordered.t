`llvm.vector.reduce.fadd` and `fmul` take a start value. They expand before
vector legalization into one extractelement and step per lane, in lane
order from the start value, as LLVM's ExpandReductions does for an ordered
reduction (isel/vector_intrinsics.py), which is right whatever fast-math
flags the call has.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o reduce.s ${TESTDIR}/reduce_ordered.ll
  $ grep -vE '^\s*\.(text|globl|p2align|type|size|section|quad)|^\.L' reduce.s
  sum8:
  \t.cfi_startproc (esc)
  \taddss\t(%rdi), %xmm0 (esc)
  \taddss\t4(%rdi), %xmm0 (esc)
  \taddss\t8(%rdi), %xmm0 (esc)
  \taddss\t12(%rdi), %xmm0 (esc)
  \taddss\t16(%rdi), %xmm0 (esc)
  \taddss\t20(%rdi), %xmm0 (esc)
  \taddss\t24(%rdi), %xmm0 (esc)
  \taddss\t28(%rdi), %xmm0 (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
  product2:
  \t.cfi_startproc (esc)
  \tmovups\t(%rdi), %xmm0 (esc)
  \tmovaps\t%xmm0, %xmm1 (esc)
  \tmulsd\t.Lconst.product2.f64.3ff0000000000000(%rip), %xmm1 (esc)
  \tpsrldq\t$8, %xmm0 (esc)
  \tmulsd\t%xmm1, %xmm0 (esc)
  \tretq (esc)
  \t.cfi_endproc (esc)
