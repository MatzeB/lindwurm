declare void @consume(i32, i32)
declare void @consume16(i16)

define void @linear(i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %loop]
  %a = add i32 %i, 4
  %b = add i32 %i, 8
  call void @consume(i32 %i, i32 %i)
  call void @consume(i32 %a, i32 %b)
  %next = add i32 %i, 1
  %again = icmp ult i32 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
define void @diamond(i32 %n, i1 %c) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %latch]
  call void @consume(i32 %i, i32 %i)
  br i1 %c, label %left, label %right
left:
  call void @consume(i32 %i, i32 %i)
  %a = add i32 %i, 4
  call void @consume(i32 %a, i32 %a)
  br label %latch
right:
  %b = add i32 %i, 8
  call void @consume(i32 %b, i32 %b)
  br label %latch
latch:
  %next = add i32 %i, 1
  call void @consume(i32 %next, i32 %next)
  %again = icmp ult i32 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
define void @early_exit(i32 %n, i1 %c) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %latch]
  br i1 %c, label %exit, label %body
body:
  call void @consume(i32 %i, i32 %i)
  br label %latch
latch:
  %next = add i32 %i, 1
  %again = icmp ult i32 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
define void @multiple(i32 %n, i1 %c) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%a, %left], [%b, %right]
  call void @consume(i32 %i, i32 %i)
  br i1 %c, label %left, label %right
left:
  %a = add i32 %i, 1
  %more_a = icmp ult i32 %a, %n
  br i1 %more_a, label %loop, label %exit
right:
  %b = add i32 %i, 1
  %more_b = icmp ult i32 %b, %n
  br i1 %more_b, label %loop, label %exit
exit:
  ret void
}
define void @truncation(i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %t32 = trunc i64 %i to i32
  %t16 = trunc i32 %t32 to i16
  call void @consume16(i16 %t16)
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
define void @masks(i32 %n, i32 %mask) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %loop]
  %fixed = and i32 %i, 7
  %variable = and i32 %i, %mask
  call void @consume(i32 %fixed, i32 %variable)
  %next = add i32 %i, 1
  %again = icmp ult i32 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
declare void @consume_ptr(ptr, ptr)
define void @pointers(ptr %base, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %p = getelementptr i8, ptr %base, i64 %i
  %p4 = getelementptr i8, ptr %p, i64 4
  %p8 = getelementptr i8, ptr %p, i64 8
  call void @consume_ptr(ptr %p, ptr %p4)
  call void @consume_ptr(ptr %p8, ptr %p8)
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}

define void @pointer_cycle(ptr %base, i64 %n) {
entry:
  br label %loop
loop:
  %p = phi ptr [%base, %entry], [%next, %loop]
  %i = phi i64 [0, %entry], [%next_i, %loop]
  %p4 = getelementptr i8, ptr %p, i64 4
  %p8 = getelementptr i8, ptr %p, i64 8
  call void @consume_ptr(ptr %p, ptr %p4)
  call void @consume_ptr(ptr %p8, ptr %p8)
  %next = getelementptr i8, ptr %p, i64 16
  %next_i = add i64 %i, 1
  %again = icmp ult i64 %next_i, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
define void @symbolic(ptr %base, i64 noundef %stride, i64 %n) {
entry:
  %twice = mul i64 %stride, 2
  %three = mul i64 %stride, 3
  %four = mul i64 %stride, 4
  br label %loop
loop:
  %p = phi ptr [%base, %entry], [%next, %loop]
  %i = phi i64 [0, %entry], [%next_i, %loop]
  %a = getelementptr i8, ptr %p, i64 %stride
  %b = getelementptr i8, ptr %p, i64 %twice
  %c = getelementptr i8, ptr %p, i64 %three
  %d = getelementptr i8, ptr %p, i64 %four
  call void @consume_ptr(ptr %p, ptr %a)
  call void @consume_ptr(ptr %b, ptr %c)
  call void @consume_ptr(ptr %d, ptr %d)
  %next = getelementptr i8, ptr %p, i64 4
  %next_i = add i64 %i, 1
  %again = icmp ult i64 %next_i, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
define void @limit(ptr %base0, ptr %base1, ptr %base2, ptr %base3, ptr %base4, ptr %base5, ptr %base6, ptr %base7, ptr %base8, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %p0 = getelementptr i8, ptr %base0, i64 %i
  call void @consume_ptr(ptr %p0, ptr %p0)
  %p1 = getelementptr i8, ptr %base1, i64 %i
  call void @consume_ptr(ptr %p1, ptr %p1)
  %p2 = getelementptr i8, ptr %base2, i64 %i
  call void @consume_ptr(ptr %p2, ptr %p2)
  %p3 = getelementptr i8, ptr %base3, i64 %i
  call void @consume_ptr(ptr %p3, ptr %p3)
  %p4 = getelementptr i8, ptr %base4, i64 %i
  call void @consume_ptr(ptr %p4, ptr %p4)
  %p5 = getelementptr i8, ptr %base5, i64 %i
  call void @consume_ptr(ptr %p5, ptr %p5)
  %p6 = getelementptr i8, ptr %base6, i64 %i
  call void @consume_ptr(ptr %p6, ptr %p6)
  %p7 = getelementptr i8, ptr %base7, i64 %i
  call void @consume_ptr(ptr %p7, ptr %p7)
  %p8 = getelementptr i8, ptr %base8, i64 %i
  call void @consume_ptr(ptr %p8, ptr %p8)
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
define void @integer_base(i32 %base, i32 %n) {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %loop]
  %a = add i32 %i, %base
  %b = add i32 %a, 4
  %c = add i32 %a, 8
  call void @consume(i32 %a, i32 %b)
  call void @consume(i32 %c, i32 %c)
  %next = add i32 %i, 1
  %again = icmp ult i32 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
declare void @consume64(i64, i64)
define void @extended_base(i32 %base, i64 %n) {
entry:
  %extended = zext i32 %base to i64
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = add i64 %i, %extended
  %b = add i64 %a, 4
  %c = add i64 %a, 8
  call void @consume64(i64 %a, i64 %b)
  call void @consume64(i64 %c, i64 %c)
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
define void @scaled_base(i32 %base, i32 %n) {
entry:
  %offset = mul i32 %base, 3
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %loop]
  %a = add i32 %i, %offset
  %b = add i32 %a, 4
  %c = add i32 %a, 8
  call void @consume(i32 %a, i32 %b)
  call void @consume(i32 %c, i32 %c)
  %next = add i32 %i, 1
  %again = icmp ult i32 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
define void @quotient_step(ptr %base, i64 %n) {
entry:
  %stride = udiv i64 %n, 3
  br label %loop
loop:
  %p = phi ptr [%base, %entry], [%next, %loop]
  %i = phi i64 [0, %entry], [%next_i, %loop]
  %a = getelementptr i8, ptr %p, i64 %stride
  %b = getelementptr i8, ptr %a, i64 %stride
  call void @consume_ptr(ptr %p, ptr %a)
  call void @consume_ptr(ptr %b, ptr %b)
  %next = getelementptr i8, ptr %p, i64 4
  %next_i = add i64 %i, 1
  %again = icmp ult i64 %next_i, %n
  br i1 %again, label %loop, label %exit
exit:
  ret void
}
