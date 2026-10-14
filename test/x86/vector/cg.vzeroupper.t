`vzeroupper` goes in front of the calls and returns that a path reaches
with a dirty upper half, as LLVM's VZeroUpperInserter puts it, unless the
call is in a loop that writes no YMM register: then once on the edges into
that loop (x86/vzeroupper.py, doc/x86_vectors.md).

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py -o - ${TESTDIR}/vzeroupper.ll | grep -E '^[a-z_]+:|ymm|vzeroupper|call|retq|^\.LBB'
  before_loop:
  \tvmovups\t.Lconst.before_loop.v256.0000000800000007000000060000000500000004000000030000000200000001(%rip), %ymm0 (esc)
  \tvmovups\t%ymm0, (%rdi) (esc)
  \tvzeroupper (esc)
  .LBB0_1:
  \tcallq\tuse@PLT (esc)
  \tretq (esc)
  dirty_loop:
  .LBB1_1:
  \tvmovups\t(%r15), %ymm0 (esc)
  \tvpaddd\t%ymm0, %ymm0, %ymm0 (esc)
  \tvmovups\t%ymm0, (%r15) (esc)
  \tvzeroupper (esc)
  \tcallq\tuse@PLT (esc)
  \tretq (esc)
  nested:
  \tvmovups\t.Lconst.nested.v256.0000000800000007000000060000000500000004000000030000000200000001(%rip), %ymm0 (esc)
  .LBB2_1:
  \tvmovups\t.Lconst.nested.v256.0000000800000007000000060000000500000004000000030000000200000001(%rip), %ymm0 (esc)
  .LBB2_2:
  \tvmovups\t%ymm0, (%r15) (esc)
  \tvzeroupper (esc)
  .LBB2_3:
  \tcallq\tuse@PLT (esc)
  \tretq (esc)
  live_through:
  \tvmovups\t(%rdi), %ymm0 (esc)
  \tvmovups\t%ymm0, (%rsp) (esc)
  \tvzeroupper (esc)
  .LBB3_1:
  .LBB3_2:
  \tcallq\tsink@PLT (esc)
  .LBB3_4:
  \tvmovups\t(%rsp), %ymm0 (esc)
  \tvpaddd\t%ymm0, %ymm0, %ymm0 (esc)
  \tvmovups\t%ymm0, (%r14) (esc)
  \tvzeroupper (esc)
  \tretq (esc)
