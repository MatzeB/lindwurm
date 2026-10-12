Both placement modes must return needed ? 3*a : a, and store 3*a only on
the side && needed path. The loop backedge must preserve both branch inputs
and the selected value across every trip.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --demand-placement -o demand.s ${TESTDIR}/demand_placement.ll
  $ cg_test.py -o baseline.s ${TESTDIR}/demand_placement.ll
  $ cg_test.py --no-demand-placement -o disabled.s ${TESTDIR}/demand_placement.ll
  $ cmp baseline.s disabled.s

Demand placement's copies must reach the same return and store uses.

  $ sed -n '/^duplicate_.*:/,/^\.Lfunc_end/p' demand.s
  duplicate_join:
  \ttestb\t$1, %sil (esc)
  \tjne\t.LBB0_3 (esc)
  \tleal\t(%rdi,%rdi,2), %eax (esc)
  \ttestb\t$1, %dl (esc)
  \tje\t.LBB0_4 (esc)
  \tretq (esc)
  .LBB0_3:
  \ttestb\t$1, %dl (esc)
  \tjne\t.LBB0_5 (esc)
  .LBB0_4:
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  .LBB0_5:
  \tleal\t(%rdi,%rdi,2), %eax (esc)
  \tmovl\t%eax, (%rcx) (esc)
  \tretq (esc)
  .Lfunc_end0:
  duplicate_loop:
  \ttestb\t$1, %sil (esc)
  \tjne\t.LBB1_2 (esc)
  \tleal\t(%rdi,%rdi,2), %eax (esc)
  \ttestb\t$1, %dl (esc)
  \tjne\t.LBB1_5 (esc)
  \tjmp\t.LBB1_3 (esc)
  .LBB1_2:
  \tleal\t(%rdi,%rdi,2), %eax (esc)
  \ttestb\t$1, %dl (esc)
  \tjne\t.LBB1_4 (esc)
  .LBB1_3:
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  \t.p2align\t4 (esc)
  .LBB1_4:
  \tmovl\t%eax, (%rcx) (esc)
  \tdecl\t%r8d (esc)
  \tjne\t.LBB1_4 (esc)
  .LBB1_5:
  \tretq (esc)
  .Lfunc_end1:

The default mode keeps a shared definition while preserving those paths.

  $ sed -n '/^duplicate_.*:/,/^\.Lfunc_end/p' baseline.s
  duplicate_join:
  \ttestb\t$1, %sil (esc)
  \tleal\t(%rdi,%rdi,2), %eax (esc)
  \tjne\t.LBB0_3 (esc)
  \ttestb\t$1, %dl (esc)
  \tje\t.LBB0_4 (esc)
  \tretq (esc)
  .LBB0_3:
  \ttestb\t$1, %dl (esc)
  \tjne\t.LBB0_5 (esc)
  .LBB0_4:
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  .LBB0_5:
  \tmovl\t%eax, (%rcx) (esc)
  \tretq (esc)
  .Lfunc_end0:
  duplicate_loop:
  \ttestb\t$1, %sil (esc)
  \tleal\t(%rdi,%rdi,2), %eax (esc)
  \tjne\t.LBB1_2 (esc)
  \ttestb\t$1, %dl (esc)
  \tjne\t.LBB1_5 (esc)
  \tjmp\t.LBB1_3 (esc)
  .LBB1_2:
  \ttestb\t$1, %dl (esc)
  \tjne\t.LBB1_4 (esc)
  .LBB1_3:
  \tmovq\t%rdi, %rax (esc)
  \tretq (esc)
  \t.p2align\t4 (esc)
  .LBB1_4:
  \tmovl\t%eax, (%rcx) (esc)
  \tdecl\t%r8d (esc)
  \tjne\t.LBB1_4 (esc)
  .LBB1_5:
  \tretq (esc)
  .Lfunc_end1:
