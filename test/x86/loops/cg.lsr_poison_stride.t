Reading a counter after its increment must not make its first value read
a poison step (lsr_poison_stride.ll).

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_poison_stride.ll
  define i64 @poison_step(i64 %step) {
  entry:
    br label %loop
  
  loop:
    %iv = phi i64 [0, %entry], [%next, %loop]
    %test = call i1 @choose(i64 noundef %iv)
    %next = add i64 %iv, %step
    br i1 %test, label %loop, label %exit
  
  exit:
    ret i64 %iv
  }
  define i64 @defined_step(i64 noundef %step) {
  entry:
    %lsr.neg = sub i64 0, %step
    br label %loop
  
  loop:
    %lsr.iv = phi i64 [%lsr.iv.next, %loop], [%lsr.neg, %entry]
    %lsr.iv.next = add i64 %lsr.iv, %step
    %test = call i1 @choose(i64 noundef %lsr.iv.next)
    br i1 %test, label %loop, label %exit
  
  exit:
    ret i64 %lsr.iv.next
  }
  define i64 @guarded_step(i64 %step) {
  entry:
    %positive = icmp sgt i64 %step, 0
    br i1 %positive, label %loop.preheader, label %exit
  
  loop.preheader:
    %lsr.neg = sub i64 0, %step
    br label %loop
  
  loop:
    %lsr.iv = phi i64 [%lsr.iv.next, %loop], [%lsr.neg, %loop.preheader]
    %lsr.iv.next = add i64 %lsr.iv, %step
    %test = call i1 @choose(i64 noundef %lsr.iv.next)
    br i1 %test, label %loop, label %loop.loopexit
  
  loop.loopexit:
    br label %exit
  
  exit:
    %result = phi i64 [0, %entry], [%lsr.iv.next, %loop.loopexit]
    ret i64 %result
  }
