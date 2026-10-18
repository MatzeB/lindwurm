define void @observe(i8 %x) { ret void }

define i8 @update(i8 %n) {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %j = phi i8 [7, %entry], [%j.next, %loop]
  %j.next = add i8 %j, 3
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  %answer = phi i8 [%j.next, %loop]
  ret i8 %answer
}

define i8 @current(i8 %n) {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %j = phi i8 [7, %entry], [%j.next, %loop]
  %j.next = add i8 %j, 3
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  %answer = phi i8 [%j, %loop]
  ret i8 %answer
}

define i8 @decrement(i8 %n) {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %j = phi i8 [7, %entry], [%j.next, %loop]
  %j.next = add i8 %j, 3
  %i.next = add i8 %i, -1
  %stop = icmp eq i8 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  %answer = phi i8 [%j.next, %loop]
  ret i8 %answer
}

define i8 @commuted(i8 %n) {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %j = phi i8 [7, %entry], [%j.next, %loop]
  %j.next = add i8 3, %j
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %n, %i.next
  br i1 %stop, label %exit, label %loop
exit:
  %answer = phi i8 [%j.next, %loop]
  ret i8 %answer
}

define i8 @flagged(i8 %n) {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %j = phi i8 [7, %entry], [%j.next, %loop]
  %j.next = add nsw i8 %j, 3
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  %answer = phi i8 [%j.next, %loop]
  ret i8 %answer
}

define i8 @dead_user(i8 %n) {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %j = phi i8 [7, %entry], [%j.next, %loop]
  %unused = mul i8 %j, %i
  %j.next = add i8 %j, 3
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  %answer = phi i8 [%j.next, %loop]
  ret i8 %answer
}

define i8 @live_phi(i8 %n) {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %j = phi i8 [7, %entry], [%j.next, %loop]
  call void @observe(i8 %j)
  %j.next = add i8 %j, 3
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  %answer = phi i8 [%j.next, %loop]
  ret i8 %answer
}

define i8 @live_update(i8 %n) {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %j = phi i8 [7, %entry], [%j.next, %loop]
  %j.next = add i8 %j, 3
  call void @observe(i8 %j.next)
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  %answer = phi i8 [%j.next, %loop]
  ret i8 %answer
}

define i8 @nonunit(i8 %n) {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %j = phi i8 [7, %entry], [%j.next, %loop]
  %j.next = add i8 %j, 3
  %i.next = add i8 %i, 2
  %stop = icmp eq i8 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  %answer = phi i8 [%j.next, %loop]
  ret i8 %answer
}

define i16 @width_mismatch(i8 %n) {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %j = phi i16 [7, %entry], [%j.next, %loop]
  %j.next = add i16 %j, 3
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  %answer = phi i16 [%j.next, %loop]
  ret i16 %answer
}

define i8 @multiple_phis(i8 %n) {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %j = phi i8 [7, %entry], [%j.next, %loop]
  %j.next = add i8 %j, 3
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  %answer = phi i8 [%j.next, %loop]
  %current = phi i8 [%j, %loop]
  %combined = add i8 %answer, %current
  ret i8 %combined
}

define i8 @wrong_edge(i8 %n) {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%i.next, %loop]
  %j = phi i8 [7, %entry], [%j.next, %loop]
  %j.next = add i8 %j, 3
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %n
  br i1 %stop, label %loop, label %exit
exit:
  %answer = phi i8 [%j.next, %loop]
  ret i8 %answer
}

define i8 @multiple_edges(i8 %n, i8 %m) {
entry:
  br label %loop
loop:
  %i = phi i8 [0, %entry], [%i.next, %latch]
  %j = phi i8 [7, %entry], [%j.next, %latch]
  %j.next = add i8 %j, 3
  %early = icmp eq i8 %i, %n
  br i1 %early, label %exit, label %latch
latch:
  %i.next = add i8 %i, 1
  %late = icmp ne i8 %i.next, %m
  br i1 %late, label %loop, label %exit
exit:
  %answer = phi i8 [%j, %loop], [%j.next, %latch]
  ret i8 %answer
}

define i8 @outside_predecessor(i8 %n, i1 %take) {
entry:
  br i1 %take, label %preheader, label %exit
preheader:
  br label %loop
loop:
  %i = phi i8 [0, %preheader], [%i.next, %loop]
  %j = phi i8 [7, %preheader], [%j.next, %loop]
  %j.next = add i8 %j, 3
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  %answer = phi i8 [%j.next, %loop], [42, %entry]
  ret i8 %answer
}

define ptr @pointer(ptr %base, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%i.next, %loop]
  %j = phi ptr [%base, %entry], [%j.next, %loop]
  %j.next = getelementptr i8, ptr %j, i64 3
  %i.next = add i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  %answer = phi ptr [%j.next, %loop]
  ret ptr %answer
}

define i64 @pointer_count(ptr %base, i64 %n) {
entry:
  %bound = getelementptr i8, ptr %base, i64 %n
  br label %loop
loop:
  %i = phi ptr [%base, %entry], [%i.next, %loop]
  %j = phi i64 [7, %entry], [%j.next, %loop]
  %j.next = add i64 %j, 3
  %i.next = getelementptr i8, ptr %i, i64 1
  %stop = icmp eq ptr %i.next, %bound
  br i1 %stop, label %exit, label %loop
exit:
  %answer = phi i64 [%j.next, %loop]
  ret i64 %answer
}
