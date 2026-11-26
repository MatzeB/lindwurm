OptimizeMax keeps an exit test whose maximum is computed in the loop
(lsr_maximum_variant.ll): both functions keep their select.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_maximum_variant.ll | grep -E '^define|select|icmp|  br i1'
  define i8 @variant_bound(i8 %n) {
    %cmp = icmp sgt i8 %iv, 1
    %max = select i1 %cmp, i8 %iv, i8 1
    %stop = icmp eq i8 %next, %max
    br i1 %stop, label %exit, label %loop
  define i8 @changing_bound(i8 %n) {
    %cmp = icmp sgt i8 %lsr.iv, 1
    %max = select i1 %cmp, i8 %lsr.iv, i8 1
    %stop = icmp eq i8 %next, %max
    br i1 %stop, label %loop.exit_crit_edge, label %latch
    %guard = icmp ult i8 %next, 6
    br i1 %guard, label %loop, label %latch.exit_crit_edge
