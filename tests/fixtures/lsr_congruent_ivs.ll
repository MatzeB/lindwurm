define i8 @plain(i8 %start, i8 %step, i8 %n) {
entry:
  %masked = and i8 %n, 7
  %bound = zext i8 %masked to i16
  %limit = add i16 %bound, 1
  br label %loop
loop:
  %a = phi i8 [%start, %entry], [%a.next, %loop]
  %b = phi i8 [%start, %entry], [%b.next, %loop]
  %i = phi i16 [0, %entry], [%i.next, %loop]
  %a.next = add i8 %a, %step
  %b.next = add i8 %b, %step
  %early = add i8 %b.next, 0
  %sum = add i8 %a, %early
  %i.next = add i16 %i, 1
  %stop = icmp eq i16 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum
}

define i8 @hoist(i8 %start, i8 %step, i8 %n) {
entry:
  %masked = and i8 %n, 7
  %bound = zext i8 %masked to i16
  %limit = add i16 %bound, 1
  br label %loop
loop:
  %a = phi i8 [%start, %entry], [%a.next, %loop]
  %b = phi i8 [%start, %entry], [%b.next, %loop]
  %i = phi i16 [0, %entry], [%i.next, %loop]
  %b.next = add i8 %b, %step
  %early = add i8 %b.next, 0
  %a.next = add i8 %a, %step
  %sum = add i8 %a, %early
  %i.next = add i16 %i, 1
  %stop = icmp eq i16 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum
}

define i8 @flagged(i8 %start, i8 %step, i8 %n) {
entry:
  %masked = and i8 %n, 7
  %bound = zext i8 %masked to i16
  %limit = add i16 %bound, 1
  br label %loop
loop:
  %a = phi i8 [%start, %entry], [%a.next, %loop]
  %b = phi i8 [%start, %entry], [%b.next, %loop]
  %i = phi i16 [0, %entry], [%i.next, %loop]
  %a.next = add nsw i8 %a, %step
  %b.next = add nsw i8 %b, %step
  %early = add i8 %b.next, 0
  %sum = add i8 %a, %early
  %i.next = add i16 %i, 1
  %stop = icmp eq i16 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum
}

define i8 @weaker_source(i8 %start, i8 %step, i8 %n) {
entry:
  %masked = and i8 %n, 7
  %bound = zext i8 %masked to i16
  %limit = add i16 %bound, 1
  br label %loop
loop:
  %a = phi i8 [%start, %entry], [%a.next, %loop]
  %b = phi i8 [%start, %entry], [%b.next, %loop]
  %i = phi i16 [0, %entry], [%i.next, %loop]
  %a.next = add nsw i8 %a, %step
  %b.next = add i8 %b, %step
  %early = add i8 %b.next, 0
  %sum = add i8 %a, %early
  %i.next = add i16 %i, 1
  %stop = icmp eq i16 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum
}

define i8 @canceled_initial(i8 %start, i8 %step, i8 %n) {
entry:
  %masked = and i8 %n, 7
  %bound = zext i8 %masked to i16
  %limit = add i16 %bound, 1
  %z = sub i8 %start, %start
  br label %loop
loop:
  %a = phi i8 [%z, %entry], [%a.next, %loop]
  %b = phi i8 [0, %entry], [%b.next, %loop]
  %i = phi i16 [0, %entry], [%i.next, %loop]
  %a.next = add i8 %a, 1
  %b.next = add i8 %b, 1
  %early = add i8 %b.next, 0
  %sum = add i8 %b, 0
  %i.next = add i16 %i, 1
  %stop = icmp eq i16 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum
}

define i8 @different_poison(i8 %start, i8 %step, i8 %n) {
entry:
  %masked = and i8 %n, 7
  %bound = zext i8 %masked to i16
  %limit = add i16 %bound, 1
  %z = sub i8 %start, %start
  %w = sub i8 %step, %step
  br label %loop
loop:
  %a = phi i8 [%z, %entry], [%a.next, %loop]
  %b = phi i8 [%w, %entry], [%b.next, %loop]
  %i = phi i16 [0, %entry], [%i.next, %loop]
  %a.next = add i8 %a, 1
  %b.next = add i8 %b, 1
  %early = add i8 %b.next, 0
  %sum = add i8 %b, 0
  %i.next = add i16 %i, 1
  %stop = icmp eq i16 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum
}

define i8 @different_start(i8 %start, i8 %step, i8 %n) {
entry:
  %masked = and i8 %n, 7
  %bound = zext i8 %masked to i16
  %limit = add i16 %bound, 1
  %other = add i8 %start, 1
  br label %loop
loop:
  %a = phi i8 [%start, %entry], [%a.next, %loop]
  %b = phi i8 [%other, %entry], [%b.next, %loop]
  %i = phi i16 [0, %entry], [%i.next, %loop]
  %a.next = add i8 %a, %step
  %b.next = add i8 %b, %step
  %early = add i8 %b.next, 0
  %sum = add i8 %a, %early
  %i.next = add i16 %i, 1
  %stop = icmp eq i16 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum
}

define i8 @different_step(i8 %start, i8 %step, i8 %n) {
entry:
  %masked = and i8 %n, 7
  %bound = zext i8 %masked to i16
  %limit = add i16 %bound, 1
  br label %loop
loop:
  %a = phi i8 [%start, %entry], [%a.next, %loop]
  %b = phi i8 [%start, %entry], [%b.next, %loop]
  %i = phi i16 [0, %entry], [%i.next, %loop]
  %a.next = add i8 %a, 1
  %b.next = add i8 %b, 2
  %early = add i8 %b.next, 0
  %sum = add i8 %a, %early
  %i.next = add i16 %i, 1
  %stop = icmp eq i16 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum
}

define i8 @constant(i8 %start, i8 %step, i8 %n) {
entry:
  %masked = and i8 %n, 7
  %bound = zext i8 %masked to i16
  %limit = add i16 %bound, 1
  br label %loop
loop:
  %a = phi i8 [7, %entry], [%a.next, %loop]
  %b = phi i8 [7, %entry], [%b.next, %loop]
  %i = phi i16 [0, %entry], [%i.next, %loop]
  %a.next = add i8 %a, 0
  %b.next = add i8 %b, 0
  %early = add i8 %b.next, 0
  %sum = add i8 %a, %early
  %i.next = add i16 %i, 1
  %stop = icmp eq i16 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum
}

define i8 @invariant(i8 %start, i8 %step, i8 %n) {
entry:
  %masked = and i8 %n, 7
  %bound = zext i8 %masked to i16
  %limit = add i16 %bound, 1
  br label %loop
loop:
  %a = phi i8 [%start, %entry], [%a.next, %loop]
  %b = phi i8 [%start, %entry], [%b.next, %loop]
  %i = phi i16 [0, %entry], [%i.next, %loop]
  %a.next = add i8 %a, 0
  %b.next = add i8 %b, 0
  %early = add i8 %b.next, 0
  %sum = add i8 %a, %early
  %i.next = add i16 %i, 1
  %stop = icmp eq i16 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum
}

define i8 @cross_block(i8 %start, i8 %step, i8 %n) {
entry:
  %masked = and i8 %n, 7
  %bound = zext i8 %masked to i16
  %limit = add i16 %bound, 1
  br label %loop
loop:
  %a = phi i8 [%start, %entry], [%a.next, %latch]
  %b = phi i8 [%start, %entry], [%b.next, %latch]
  %i = phi i16 [0, %entry], [%i.next, %latch]
  %b.next = add i8 %b, %step
  %early = add i8 %b.next, 0
  %sum = add i8 %a, %early
  br label %latch
latch:
  %a.next = add i8 %a, %step
  %i.next = add i16 %i, 1
  %stop = icmp eq i16 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum
}

define i8 @late_step(i8 %start, i8 %step, i8 %n) {
entry:
  %masked = and i8 %n, 7
  %bound = zext i8 %masked to i16
  %limit = add i16 %bound, 1
  br label %loop
loop:
  %a = phi i8 [%start, %entry], [%a.next, %latch]
  %b = phi i8 [%start, %entry], [%b.next, %latch]
  %i = phi i16 [0, %entry], [%i.next, %latch]
  %b.next = add i8 %b, %step
  %early = add i8 %b.next, 0
  %sum = add i8 %a, %early
  br label %latch
latch:
  %late = add i8 %step, 0
  %a.next = add i8 %a, %late
  %i.next = add i16 %i, 1
  %stop = icmp eq i16 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %sum
}

define i64 @pointer(ptr %base, i8 %n) {
entry:
  %masked = and i8 %n, 7
  %bound = zext i8 %masked to i16
  %limit = add i16 %bound, 1
  br label %loop
loop:
  %a = phi ptr [%base, %entry], [%a.next, %loop]
  %b = phi ptr [%base, %entry], [%b.next, %loop]
  %i = phi i16 [0, %entry], [%i.next, %loop]
  %a.next = getelementptr i8, ptr %a, i64 3
  %b.next = getelementptr i8, ptr %b, i64 3
  %left = ptrtoint ptr %a to i64
  %right = ptrtoint ptr %b.next to i64
  %sum = add i64 %left, %right
  %i.next = add i16 %i, 1
  %stop = icmp eq i16 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i64 %sum
}
