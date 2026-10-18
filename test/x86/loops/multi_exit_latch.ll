target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
define i64 @multi_exit(ptr %input, i64 %n) {
entry:
 br label %header
header:
 %i = phi i64 [0, %entry], [%next1, %left], [%next2, %middle], [%next3, %right]
 %p = getelementptr i8, ptr %input, i64 %i
 %v = load i8, ptr %p, align 1
 %c = icmp eq i8 %v, 0
 br i1 %c, label %left, label %dispatch
dispatch:
 %c2 = icmp eq i8 %v, 1
 br i1 %c2, label %middle, label %right
left:
 %next1 = add i64 %i, 1
 %done1 = icmp eq i64 %next1, %n
 br i1 %done1, label %exit1, label %header
middle:
 %next2 = add i64 %i, 1
 %done2 = icmp eq i64 %next2, %n
 br i1 %done2, label %exit2, label %header
right:
 %next3 = add i64 %i, 1
 %done3 = icmp eq i64 %next3, %n
 br i1 %done3, label %exit3, label %header
exit1:
 ret i64 1
exit2:
 ret i64 2
exit3:
 ret i64 3
}
