Direct alloca contents die at each load, so the next alloca's store may reuse
that offset. Overlapping contents must keep distinct offsets. Disabling coloring preserves the two offsets and larger frame.

Address-taken arrays remain separate despite disjoint lifetime markers: this
records the remaining lifetime-analysis gap, not a requirement to keep it.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py ${TESTDIR}/stack_coloring_alloca.ll | sed -n '/^direct_locals:/,/^\.Lfunc_end/p; /^overlapping_locals:/,/^\.Lfunc_end/p; /^marked_locals:/,/^\.Lfunc_end/p'
  direct_locals:
  \tsubq\t$8, %rsp (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tmovq\t%rsi, (%rsp) (esc)
  \tmovq\t(%rsp), %rcx (esc)
  \taddq\t%rcx, %rax (esc)
  \taddq\t$8, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
  overlapping_locals:
  \tsubq\t$24, %rsp (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t%rsi, 8(%rsp) (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tmovq\t8(%rsp), %rcx (esc)
  \taddq\t%rcx, %rax (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end1:
  marked_locals:
  \tsubq\t$136, %rsp (esc)
  \tleaq\t(%rsp), %rdi (esc)
  \tcallq\tuse@PLT (esc)
  \tleaq\t64(%rsp), %rdi (esc)
  \tcallq\tuse@PLT (esc)
  \taddq\t$136, %rsp (esc)
  \tretq (esc)
  .Lfunc_end2:

  $ cg_test.py --no-stack-coloring ${TESTDIR}/stack_coloring_alloca.ll | sed -n '/^direct_locals:/,/^\.Lfunc_end/p'
  direct_locals:
  \tsubq\t$24, %rsp (esc)
  \tmovq\t%rdi, (%rsp) (esc)
  \tmovq\t(%rsp), %rax (esc)
  \tmovq\t%rsi, 8(%rsp) (esc)
  \tmovq\t8(%rsp), %rcx (esc)
  \taddq\t%rcx, %rax (esc)
  \taddq\t$24, %rsp (esc)
  \tretq (esc)
  .Lfunc_end0:
