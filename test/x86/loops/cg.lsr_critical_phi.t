Both incoming values of the counter are rewritten, on edges of their own,
and the phis keep their entries' order.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_critical_phi.ll | grep -E ' = phi|crit_edge:'
    %lsr.iv = phi i32 [%lsr.iv.next, %latch], [1, %entry]
  loop.join_crit_edge:
  mid.join_crit_edge:
    %v = phi i32 [%lsr.iv, %loop.join_crit_edge], [%lsr.iv, %mid.join_crit_edge], [7, %other]
    %lsr.iv = phi i32 [%lsr.iv.next, %latch], [1, %loop.preheader]
  loop.loop.loopexit_crit_edge:
  right.loop.loopexit_crit_edge:
    %value = phi i32 [0, %entry], [%lsr.iv, %loop.loopexit]
