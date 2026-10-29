target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@byte = internal global i8 0
@failures = internal global i32 0
@name = private constant [20 x i8] c"logical select bits\00"
declare i32 @puts(ptr)
define internal void @check(i1 %ok) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr @name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}
declare i32 @low_bit_or(ptr, i32)
declare i32 @low_bit_and(ptr, i32)
declare i32 @nested_low_bit_or(ptr, i32)
define i32 @main() {
entry:
  br label %loop
loop:
  %i = phi i32 [0, %entry], [%next, %loop]
  %v = trunc i32 %i to i8
  store i8 %v, ptr @byte
  %low = and i32 %i, 1
  %r0_0 = call i32 @low_bit_or(ptr @byte, i32 0)
  %ok0_0 = icmp eq i32 %r0_0, %low
  call void @check(i1 %ok0_0)
  %r0_1 = call i32 @low_bit_and(ptr @byte, i32 0)
  %ok0_1 = icmp eq i32 %r0_1, 0
  call void @check(i1 %ok0_1)
  %r0_2 = call i32 @nested_low_bit_or(ptr @byte, i32 0)
  %ok0_2 = icmp eq i32 %r0_2, %low
  call void @check(i1 %ok0_2)
  %r1_0 = call i32 @low_bit_or(ptr @byte, i32 -7)
  %ok1_0 = icmp eq i32 %r1_0, 1
  call void @check(i1 %ok1_0)
  %r1_1 = call i32 @low_bit_and(ptr @byte, i32 -7)
  %ok1_1 = icmp eq i32 %r1_1, %low
  call void @check(i1 %ok1_1)
  %r1_2 = call i32 @nested_low_bit_or(ptr @byte, i32 -7)
  %ok1_2 = icmp eq i32 %r1_2, 1
  call void @check(i1 %ok1_2)
  %r2_0 = call i32 @low_bit_or(ptr @byte, i32 256)
  %ok2_0 = icmp eq i32 %r2_0, 1
  call void @check(i1 %ok2_0)
  %r2_1 = call i32 @low_bit_and(ptr @byte, i32 256)
  %ok2_1 = icmp eq i32 %r2_1, %low
  call void @check(i1 %ok2_1)
  %r2_2 = call i32 @nested_low_bit_or(ptr @byte, i32 256)
  %ok2_2 = icmp eq i32 %r2_2, 1
  call void @check(i1 %ok2_2)
  %next = add i32 %i, 1
  %more = icmp ult i32 %next, 256
  br i1 %more, label %loop, label %done
done:
  %result = load i32, ptr @failures
  ret i32 %result
}
