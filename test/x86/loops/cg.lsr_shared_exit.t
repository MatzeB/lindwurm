Two loops leave for one block. All loops have exit blocks of their own before
the first one is reduced, so that its rewrite of the phi `%buffer` does not
split the second loop's edges to it one by one.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_shared_exit.ll | grep -E 'crit_edge|loopexit|merge'
    br i1 %a.zero, label %first.loopexit, label %first.latch
    br i1 %b.zero, label %second.loopexit, label %second.more
    br i1 %b.large, label %second.loopexit, label %second.latch
  first.loopexit:
  second.loopexit:
    %why.merge = phi i64 [2, %second], [3, %second.more]
    %buffer = phi ptr [null, %entry], [%p, %first.loopexit], [%p, %second.loopexit]
    %why = phi i64 [0, %entry], [1, %first.loopexit], [%why.merge, %second.loopexit]
