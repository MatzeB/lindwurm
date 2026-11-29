The expander reuses its own phi: one phi, one start.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_own_phi.ll | sed -n '/^loop.preheader:/,/^found:/p'
  loop.preheader:
    %lsr.udiv = lshr i32 %flags, 2
    %lsr.cast = trunc i32 %lsr.udiv to i3
    %lsr.cast1 = zext i3 %lsr.cast to i32
    %lsr.cast2 = zext i32 %lsr.cast1 to i64
    %lsr.mul = mul i64 %lsr.cast2, %width
    %lsr.add = add i64 %lsr.mul, %length
    %lsr.add1 = add i64 %lsr.add, -1
    %scevgep = getelementptr i8, ptr %base, i64 %lsr.add1
    br label %loop
  
  loop:
    %lsr.iv = phi ptr [%scevgep1, %latch], [%scevgep, %loop.preheader]
    %byte = load i8, ptr %lsr.iv
    %match = icmp eq i8 %byte, %c
    br i1 %match, label %found, label %latch
  
  latch:
    %scevgep1 = getelementptr i8, ptr %lsr.iv, i64 -1
    %scevgep2 = getelementptr i8, ptr %scevgep1, i64 1
    %more = icmp ugt ptr %scevgep2, %first
    br i1 %more, label %loop, label %loop.loopexit
  
  found:
