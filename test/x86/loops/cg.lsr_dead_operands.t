The bounds the exit tests read are gone once the tests compare a counter
with zero: of @rounded's `and` and @larger's `mul`, `select` and compare,
only the expansions of the counters' starts remain.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_dead_operands.ll
  define void @rounded(ptr %records, i64 %n) {
  entry:
    %lsr.udiv = lshr i64 %n, 2
    %lsr.cast = trunc i64 %lsr.udiv to i62
    %lsr.cast1 = zext i62 %lsr.cast to i64
    %lsr.shl = shl i64 %lsr.cast1, 2
    br label %loop
  
  loop:
    %lsr.iv1 = phi ptr [%scevgep, %loop], [%records, %entry]
    %lsr.iv = phi i64 [%lsr.iv.next, %loop], [%lsr.shl, %entry]
    store i32 7, ptr %lsr.iv1, align 4
    %lsr.iv.next = add i64 %lsr.iv, -4
    %scevgep = getelementptr i8, ptr %lsr.iv1, i64 48
    %done = icmp eq i64 %lsr.iv.next, 0
    br i1 %done, label %exit, label %loop
  
  exit:
    ret void
  }
  define void @larger(ptr %records, i64 %a, i64 %b) {
  entry:
    %umax = icmp ugt i64 %b, %a
    %umax1 = select i1 %umax, i64 %b, i64 %a
    %lsr.mul = mul i64 %umax1, 3
    br label %loop
  
  loop:
    %lsr.iv1 = phi ptr [%scevgep, %loop], [%records, %entry]
    %lsr.iv = phi i64 [%lsr.iv.next, %loop], [%lsr.mul, %entry]
    store i32 7, ptr %lsr.iv1, align 4
    %lsr.iv.next = add i64 %lsr.iv, -3
    %scevgep = getelementptr i8, ptr %lsr.iv1, i64 36
    %done = icmp eq i64 %lsr.iv.next, 0
    br i1 %done, label %exit, label %loop
  
  exit:
    ret void
  }
