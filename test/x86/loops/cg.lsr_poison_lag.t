A phi that takes another recurrence one iteration late keeps its own
value where its start may be poison and the other's is not
(lsr_poison_lag.ll): both functions still return the phi.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_poison_lag.ll | grep -E '^define|%t = |%late = |  ret'
  define i64 @poison_lag(i64 %x) {
    %t = phi i64 [%x, %entry], [%q, %loop]
    ret i64 %t
  define i64 @nested_poison_lag(i64 %x, i1 %again) {
    %late = phi i64 [%initial, %outer], [%current, %inner]
    ret i64 %late
