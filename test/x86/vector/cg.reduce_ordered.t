`llvm.vector.reduce.fadd` and `fmul` take a start value and are reduced in
lane order from it (isel/vector_legalize.py), which is right whatever
fast-math flags the call has: each lane one `addss` or `mulsd`, with its
load folded.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py -o reduce.s ${TESTDIR}/reduce_ordered.ll
  $ grep -vE '^\s*\.(text|globl|p2align|type|size|section|quad)|^\.L' reduce.s
  sum8:
  \taddss\t(%rdi), %xmm0 (esc)
  \taddss\t4(%rdi), %xmm0 (esc)
  \taddss\t8(%rdi), %xmm0 (esc)
  \taddss\t12(%rdi), %xmm0 (esc)
  \taddss\t16(%rdi), %xmm0 (esc)
  \taddss\t20(%rdi), %xmm0 (esc)
  \taddss\t24(%rdi), %xmm0 (esc)
  \taddss\t28(%rdi), %xmm0 (esc)
  \tretq (esc)
  product2:
  \tmovsd\t.Lconst.product2.f64.3ff0000000000000(%rip), %xmm0 (esc)
  \tmulsd\t(%rdi), %xmm0 (esc)
  \tmulsd\t8(%rdi), %xmm0 (esc)
  \tretq (esc)
