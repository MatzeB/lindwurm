declare void @observe(i64)
declare void @observe_test(i1)

define i64 @move_compare(i64 %n) {
entry:
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %loop]
  %next = add i64 %iv, 1
  %test = icmp ult i64 %next, %n
  call void @observe(i64 %iv)
  br i1 %test, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @clone_compare(i64 %n) {
entry:
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %loop]
  %next = add i64 %iv, 1
  %test = icmp ult i64 %next, %n
  call void @observe_test(i1 %test)
  br i1 %test, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @adjacent(i64 %n) {
entry:
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %loop]
  %next = add i64 %iv, 1
  %test = icmp ult i64 %next, %n
  br i1 %test, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @not_rotated(i64 %n) {
entry:
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %latch]
  %test = icmp ult i64 %iv, %n
  br i1 %test, label %latch, label %exit
latch:
  %next = add i64 %iv, 1
  br label %loop
exit:
  ret i64 %iv
}

define i64 @early_reuse(i64 %n) {
entry:
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %latch]
  %early = icmp ult i64 %iv, 5
  br i1 %early, label %latch, label %exit
latch:
  call void @observe(i64 %iv)
  %next = add i64 %iv, 1
  %test = icmp ult i64 %next, %n
  br i1 %test, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @early_no_reuse(i64 %n) {
entry:
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %latch]
  %triple = mul i64 %iv, 3
  %early = icmp ult i64 %triple, 15
  br i1 %early, label %latch, label %exit
latch:
  %seven = mul i64 %iv, 7
  call void @observe(i64 %seven)
  %next = add i64 %iv, 1
  %test = icmp ult i64 %next, %n
  br i1 %test, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @early_address_reuse(ptr %p, i64 %n) {
entry:
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %latch]
  %triple = mul i64 %iv, 3
  %early = icmp ult i64 %triple, 15
  br i1 %early, label %latch, label %exit
latch:
  %six = mul i64 %iv, 6
  %address = getelementptr i8, ptr %p, i64 %six
  %loaded = load i8, ptr %address
  %value = zext i8 %loaded to i64
  call void @observe(i64 %value)
  %next = add i64 %iv, 1
  %test = icmp ult i64 %next, %n
  br i1 %test, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @bypassable_exit(i1 %skip, i64 %n) {
entry:
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %latch]
  br i1 %skip, label %latch, label %guard
guard:
  %early = icmp ult i64 %iv, 5
  br i1 %early, label %latch, label %exit
latch:
  %next = add i64 %iv, 1
  %test = icmp ult i64 %next, %n
  br i1 %test, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @sink_to_latch(i64 %n) {
entry:
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %latch]
  %test = icmp ult i64 %iv, %n
  call void @observe(i64 %iv)
  br label %latch
latch:
  %next = add i64 %iv, 1
  br i1 %test, label %loop, label %exit
exit:
  ret i64 %iv
}

define i64 @shared_exits(i64 %n) {
entry:
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %latch]
  %triple = mul i64 %iv, 3
  %test = icmp ult i64 %triple, %n
  %unused = add i64 %iv, 17
  br i1 %test, label %latch, label %exit
latch:
  %next = add i64 %iv, 1
  br i1 %test, label %loop, label %exit
exit:
  ret i64 %iv
}
