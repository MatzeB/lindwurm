; Existing constant-step increment placement.

define i8 @add(i8 %start, i8 %step, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %loop
loop:
  %iv = phi i8 [%start, %entry], [%next, %latch]
  %i = phi i8 [0, %entry], [%i.next, %latch]
  %next = add i8 %iv, 1
  br label %latch
latch:
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %iv
}

define i8 @commuted(i8 %start, i8 %step, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %loop
loop:
  %iv = phi i8 [%start, %entry], [%next, %latch]
  %i = phi i8 [0, %entry], [%i.next, %latch]
  %next = add i8 1, %iv
  br label %latch
latch:
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %iv
}

define i8 @subtract(i8 %start, i8 %step, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %loop
loop:
  %iv = phi i8 [%start, %entry], [%next, %latch]
  %i = phi i8 [0, %entry], [%i.next, %latch]
  %next = sub i8 %iv, 1
  br label %latch
latch:
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %iv
}

define i8 @reversed_subtract(i8 %start, i8 %step, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %loop
loop:
  %iv = phi i8 [%start, %entry], [%next, %latch]
  %i = phi i8 [0, %entry], [%i.next, %latch]
  %next = sub i8 1, %iv
  br label %latch
latch:
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %iv
}

define i8 @variable_step(i8 %start, i8 %step, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %loop
loop:
  %iv = phi i8 [%start, %entry], [%next, %latch]
  %i = phi i8 [0, %entry], [%i.next, %latch]
  %next = add i8 %iv, %step
  br label %latch
latch:
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %iv
}

define i8 @early_use(i8 %start, i8 %step, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %loop
loop:
  %iv = phi i8 [%start, %entry], [%next, %latch]
  %i = phi i8 [0, %entry], [%i.next, %latch]
  %next = add i8 %iv, 1
  %early = add i8 %next, %iv
  br label %latch
latch:
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %early
}

define i8 @same_block(i8 %start, i8 %step, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %loop
loop:
  %iv = phi i8 [%start, %entry], [%next, %latch]
  %i = phi i8 [0, %entry], [%i.next, %latch]
  br label %latch
latch:
  %next = add i8 %iv, 1
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %iv
}

define i8 @bypass_edge(i8 %start, i8 %step, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %loop
loop:
  %iv = phi i8 [%start, %entry], [%next, %latch]
  %i = phi i8 [0, %entry], [%i.next, %latch]
  %next = add i8 %iv, 1
  br i1 %enter, label %exit, label %latch
latch:
  %i.next = add i8 %i, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  %result = phi i8 [%next, %loop], [%iv, %latch]
  ret i8 %result
}

define i8 @speculative(i8 %start, i8 %step, i8 %n, i1 %enter) {
entry:
  %mask = and i8 %n, 7
  %limit = add i8 %mask, 1
  br label %loop
loop:
  %iv = phi i8 [%start, %entry], [%next, %latch]
  %i = phi i8 [0, %entry], [%i.next, %latch]
  %i.next = add i8 %i, 1
  br i1 %enter, label %latch, label %exit
latch:
  %next = add nsw i8 %iv, 1
  %stop = icmp eq i8 %i.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  %result = phi i8 [%iv, %loop], [%iv, %latch]
  ret i8 %result
}

define i8 @multiple_latches(i8 %start, i8 %step, i8 %n, i1 %enter) {
entry:
  br label %loop
loop:
  %iv = phi i8 [%start, %entry], [%next, %left], [%next, %right]
  %next = add i8 %iv, 1
  br i1 %enter, label %left, label %right
left:
  br label %loop
right:
  %stop = icmp eq i8 %next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret i8 %iv
}
