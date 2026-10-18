declare i8 @llvm.umin.i8(i8, i8)
declare i8 @llvm.umax.i8(i8, i8)

define i8 @guarded(i8 %n, i1 %choose) {
entry:
  %adjusted = add i8 %n, -1
  %guard = icmp ult i8 %adjusted, 100
  br i1 %guard, label %preheader, label %exit
preheader:
  br label %loop
loop:
  %iv = phi i8 [ 0, %preheader ], [ %next, %loop ]
  %mask = and i8 %n, 15
  %negative_mask = and i8 %n, -8
  %shift = lshr i8 %n, 3
  %quotient = udiv i8 %n, 7
  %or = or i8 %mask, %shift
  %zext = zext i8 %mask to i64
  %plain_sext = sext i8 %n to i64
  %sext = sext i8 %negative_mask to i64
  %sum = add i8 %mask, %shift
  %product = mul i8 %mask, %shift
  %minimum = call i8 @llvm.umin.i8(i8 %n, i8 23)
  %maximum = call i8 @llvm.umax.i8(i8 %mask, i8 3)
  %next = add nuw i8 %iv, 1
  %stop = icmp ult i8 %next, %n
  br i1 %stop, label %loop, label %exit
exit:
  ret i8 0
}

define i8 @falling(i8 %n) {
entry:
  %guard = icmp ule i8 %n, 20
  br i1 %guard, label %preheader, label %exit
preheader:
  br label %loop
loop:
  %iv = phi i8 [ 100, %preheader ], [ %next, %loop ]
  %next = sub i8 %iv, 2
  %go = icmp ugt i8 %next, %n
  br i1 %go, label %loop, label %exit
exit:
  ret i8 0
}

define i8 @signed_counter(i8 %n) {
entry:
  %guard = icmp slt i8 %n, 30
  br i1 %guard, label %preheader, label %exit
preheader:
  br label %loop
loop:
  %iv = phi i8 [ -10, %preheader ], [ %next, %loop ]
  %next = add nsw i8 %iv, 3
  %go = icmp sle i8 %next, %n
  br i1 %go, label %loop, label %exit
exit:
  ret i8 0
}

define i8 @nested_range(i8 %n, i1 %again) {
entry:
  %bound = and i8 %n, 15
  br label %outer
outer:
  %i = phi i8 [ 0, %entry ], [ %i_next, %latch ]
  br label %inner
inner:
  %j = phi i8 [ 2, %outer ], [ %j_next, %inner ]
  %sum = add i8 %i, %j
  %j_next = add i8 %j, 1
  %inner_go = icmp ult i8 %j_next, 10
  br i1 %inner_go, label %inner, label %latch
latch:
  %i_next = add i8 %i, 1
  %outer_go = icmp ult i8 %i_next, %bound
  br i1 %outer_go, label %outer, label %exit
exit:
  ret i8 %sum
}

define i8 @merged(i8 %n, i1 %choose) {
entry:
  br i1 %choose, label %left, label %right
left:
  %a = and i8 %n, 7
  br label %preheader
right:
  %b = and i8 %n, 15
  br label %preheader
preheader:
  %bound = phi i8 [ %a, %left ], [ %b, %right ]
  br label %loop
loop:
  %iv = phi i8 [ 0, %preheader ], [ %next, %loop ]
  %next = add i8 %iv, 1
  %go = icmp ult i8 %next, %bound
  br i1 %go, label %loop, label %exit
exit:
  ret i8 %next
}

define i8 @guard_chain(i8 %n) {
entry:
  %mask = and i8 %n, 31
  %small = icmp ugt i8 8, %mask
  br i1 %small, label %check_nonzero, label %exit
check_nonzero:
  %nonzero = icmp ne i8 %mask, 0
  br i1 %nonzero, label %preheader, label %exit
preheader:
  br label %loop
loop:
  %iv = phi i8 [ 0, %preheader ], [ %next, %loop ]
  %next = add i8 %iv, 1
  %go = icmp ult i8 %next, %mask
  br i1 %go, label %loop, label %exit
exit:
  ret i8 0
}
