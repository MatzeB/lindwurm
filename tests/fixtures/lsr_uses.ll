declare void @consume(i64)

define i64 @edge_exit(i64 %start, i64 %step, i64 %limit, i1 %skip) {
entry:
  br i1 %skip, label %exit, label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %latch ]
  %self = icmp eq i64 %iv, %iv
  %early = icmp eq i64 %iv, %limit
  br i1 %early, label %exit, label %latch
latch:
  %next = add i64 %iv, %step
  %go = icmp ne i64 %next, %limit
  br i1 %go, label %loop, label %exit
exit:
  %result = phi i64 [ %start, %entry ], [ %iv, %loop ], [ %next, %latch ]
  ret i64 %result
}

define i64 @after_latch(i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ 0, %entry ], [ %next, %latch ]
  br label %latch
latch:
  %next = add i64 %iv, 1
  br i1 %again, label %loop, label %exit
exit:
  %done = add i64 %next, 5
  ret i64 %done
}

define ptr @memory(ptr %base, i64 %step, i32 %expected, i32 %replacement, i1 %again) {
entry:
  br label %loop
loop:
  %p = phi ptr [ %base, %entry ], [ %next, %loop ]
  %load = load volatile i32, ptr %p
  store i32 %expected, ptr %p
  store ptr %p, ptr %p
  %rmw = atomicrmw add ptr %p, i32 %replacement seq_cst
  %cmp = cmpxchg ptr %p, i32 %expected, i32 %replacement seq_cst monotonic
  %next = getelementptr i8, ptr %p, i64 %step
  br i1 %again, label %loop, label %exit
exit:
  ret ptr %p
}

define ptr @pointer_compare(ptr %base, i64 %step, i1 %again) {
entry:
  %bound = getelementptr i8, ptr %base, i64 64
  br label %loop
loop:
  %p = phi ptr [ %base, %entry ], [ %next, %loop ]
  %samebase = icmp eq ptr %p, %bound
  %null = icmp ne ptr %p, null
  %self = icmp eq ptr %p, %p
  %next = getelementptr i8, ptr %p, i64 %step
  br i1 %again, label %loop, label %exit
exit:
  ret ptr %p
}

define i64 @mixed_phi(i64 %start, i1 %again) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ %start, %entry ], [ %next, %latch ]
  %early = icmp ult i64 %iv, 10
  br i1 %early, label %exit, label %latch
latch:
  %next = add i64 %iv, 1
  br i1 %again, label %loop, label %after
after:
  call void @consume(i64 %iv)
  br label %exit
exit:
  %result = phi i64 [ %iv, %loop ], [ %iv, %after ]
  ret i64 %result
}
