Strength reduction rewrites a `samesign` exit compare into a count to zero
and keeps the flag, as LLVM 23's loop-reduce does.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_samesign_compare.ll | grep -E '^define|lsr.iv.next =|icmp'
  define i64 @count(i64 %start, i64 %end) {
    %lsr.iv.next = add i64 %lsr.iv, -2
    %done = icmp samesign eq i64 %lsr.iv.next, 0
  define void @strided(ptr %p, i32 %n) {
    %lsr.iv.next = add i32 %lsr.iv, -1
    %done = icmp samesign ne i32 %lsr.iv.next, 0
