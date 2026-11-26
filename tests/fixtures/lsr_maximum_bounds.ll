define i8 @sgt_eq(i8 %n) {
entry:
  %cmp = icmp sgt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @sgt_ne(i8 %n) {
entry:
  %cmp = icmp sgt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp ne i8 %next, %max
  br i1 %stop, label %loop, label %exit
exit:
  ret i8 %sum.next
}

define i8 @sge_eq(i8 %n) {
entry:
  %cmp = icmp sge i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @sge_ne(i8 %n) {
entry:
  %cmp = icmp sge i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp ne i8 %next, %max
  br i1 %stop, label %loop, label %exit
exit:
  ret i8 %sum.next
}

define i8 @slt_eq(i8 %n) {
entry:
  %cmp = icmp slt i8 %n, 1
  %max = select i1 %cmp, i8 1, i8 %n
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @slt_ne(i8 %n) {
entry:
  %cmp = icmp slt i8 %n, 1
  %max = select i1 %cmp, i8 1, i8 %n
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp ne i8 %next, %max
  br i1 %stop, label %loop, label %exit
exit:
  ret i8 %sum.next
}

define i8 @sle_eq(i8 %n) {
entry:
  %cmp = icmp sle i8 %n, 1
  %max = select i1 %cmp, i8 1, i8 %n
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @sle_ne(i8 %n) {
entry:
  %cmp = icmp sle i8 %n, 1
  %max = select i1 %cmp, i8 1, i8 %n
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp ne i8 %next, %max
  br i1 %stop, label %loop, label %exit
exit:
  ret i8 %sum.next
}

define i8 @ugt_eq(i8 %n) {
entry:
  %cmp = icmp ugt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @ugt_ne(i8 %n) {
entry:
  %cmp = icmp ugt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp ne i8 %next, %max
  br i1 %stop, label %loop, label %exit
exit:
  ret i8 %sum.next
}

define i8 @uge_eq(i8 %n) {
entry:
  %cmp = icmp uge i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @uge_ne(i8 %n) {
entry:
  %cmp = icmp uge i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp ne i8 %next, %max
  br i1 %stop, label %loop, label %exit
exit:
  ret i8 %sum.next
}

define i8 @ult_eq(i8 %n) {
entry:
  %cmp = icmp ult i8 %n, 1
  %max = select i1 %cmp, i8 1, i8 %n
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @ult_ne(i8 %n) {
entry:
  %cmp = icmp ult i8 %n, 1
  %max = select i1 %cmp, i8 1, i8 %n
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp ne i8 %next, %max
  br i1 %stop, label %loop, label %exit
exit:
  ret i8 %sum.next
}

define i8 @ule_eq(i8 %n) {
entry:
  %cmp = icmp ule i8 %n, 1
  %max = select i1 %cmp, i8 1, i8 %n
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @ule_ne(i8 %n) {
entry:
  %cmp = icmp ule i8 %n, 1
  %max = select i1 %cmp, i8 1, i8 %n
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp ne i8 %next, %max
  br i1 %stop, label %loop, label %exit
exit:
  ret i8 %sum.next
}

define i8 @offset_sgt_eq(i8 %n) {
entry:
  %inc = add nsw i8 %n, 1
  %cmp = icmp sgt i8 %n, 0
  %max = select i1 %cmp, i8 %inc, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @offset_sgt_ne(i8 %n) {
entry:
  %inc = add nsw i8 %n, 1
  %cmp = icmp sgt i8 %n, 0
  %max = select i1 %cmp, i8 %inc, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp ne i8 %next, %max
  br i1 %stop, label %loop, label %exit
exit:
  ret i8 %sum.next
}

define i8 @offset_sle_eq(i8 %n) {
entry:
  %inc = add nsw i8 %n, 1
  %cmp = icmp sle i8 %n, 0
  %max = select i1 %cmp, i8 1, i8 %inc
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @offset_sle_ne(i8 %n) {
entry:
  %inc = add nsw i8 %n, 1
  %cmp = icmp sle i8 %n, 0
  %max = select i1 %cmp, i8 1, i8 %inc
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp ne i8 %next, %max
  br i1 %stop, label %loop, label %exit
exit:
  ret i8 %sum.next
}

define i8 @offset_range(i8 %n) {
entry:
  %bounded = and i8 %n, 63
  %inc = add i8 1, %bounded
  %cmp = icmp sge i8 %bounded, 0
  %max = select i1 %cmp, i8 %inc, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @wrong_edge(i8 %n) {
entry:
  %cmp = icmp sgt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %loop, label %exit
exit:
  ret i8 %sum.next
}

define i8 @wrong_start(i8 %n) {
entry:
  %cmp = icmp sgt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [1, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @wrong_step(i8 %n) {
entry:
  %cmp = icmp sgt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 2
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @shared_select(i8 %n) {
entry:
  %cmp = icmp sgt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  %other = add i8 %max, %iv
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @minimum(i8 %n) {
entry:
  %cmp = icmp slt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @offset_wrap(i8 %n) {
entry:
  %inc = add i8 %n, 1
  %cmp = icmp sgt i8 %n, 0
  %max = select i1 %cmp, i8 %inc, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @variant_bound(i8 %n) {
entry:
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %cmp = icmp sgt i8 %iv, 1
  %max = select i1 %cmp, i8 %iv, i8 1
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

; The equality test is bypassed exactly when the counter meets its target.
define i8 @bypassable(i8 %n) {
entry:
  %cmp = icmp sgt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %latch]
  %sum = phi i8 [0, %entry], [%sum.next, %latch]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %skip = icmp eq i8 %next, 3
  br i1 %skip, label %latch, label %check
check:
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %latch
latch:
  %guard = icmp ult i8 %next, 6
  br i1 %guard, label %loop, label %exit
exit:
  ret i8 %sum.next
}

; A fresh maximum on each iteration is not a fixed trip-count bound.
define i8 @changing_bound(i8 %n) {
entry:
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %latch]
  %sum = phi i8 [0, %entry], [%sum.next, %latch]
  %vary = sub i8 2, %iv
  %cmp = icmp sgt i8 %vary, 1
  %max = select i1 %cmp, i8 %vary, i8 1
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %latch
latch:
  %guard = icmp ult i8 %next, 6
  br i1 %guard, label %loop, label %exit
exit:
  ret i8 %sum.next
}

define i8 @commuted(i8 %n) {
entry:
  %cmp = icmp slt i8 1, %n
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @commuted_compare(i8 %n) {
entry:
  %cmp = icmp sgt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %max, %next
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}

define i8 @loop_select(i8 %n) {
entry:
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %sum = phi i8 [0, %entry], [%sum.next, %loop]
  %cmp = icmp sgt i8 %n, 1
  %max = select i1 %cmp, i8 %n, i8 1
  %sum.next = add i8 %sum, %iv
  %next = add i8 %iv, 1
  %stop = icmp eq i8 %next, %max
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum.next
}
