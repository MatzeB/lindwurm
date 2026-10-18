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
