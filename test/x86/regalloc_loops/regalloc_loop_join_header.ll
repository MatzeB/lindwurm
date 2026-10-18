; Reduced sieve-shaped join: an inner loop prevents an if-hammock home,
; while the final call makes the increment prefer a callee-saved register.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
define void @sieve_count(ptr %flags, i64 %n, ptr %out) {
entry:
 %valid = icmp ugt i64 %n, 2
 br i1 %valid, label %header, label %exit
header:
 %i = phi i64 [2, %entry], [%next, %join]
 %count = phi i32 [0, %entry], [%merged, %join]
 %p = getelementptr i32, ptr %flags, i64 %i
 %flag = load i32, ptr %p
 %zero = icmp eq i32 %flag, 0
 br i1 %zero, label %join, label %prime
prime:
 %start = shl i64 %i, 1
 %more = icmp ult i64 %start, %n
 br i1 %more, label %inner, label %increment
inner:
 %j = phi i64 [%start, %prime], [%jnext, %inner]
 %jnext = add i64 %j, %i
 %again = icmp ult i64 %jnext, %n
 br i1 %again, label %inner, label %increment
increment:
 %updated = add i32 %count, 1
 br label %join
join:
 %merged = phi i32 [%count, %header], [%updated, %increment]
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %n
 br i1 %done, label %exit, label %header
exit:
 %result = phi i32 [0, %entry], [%merged, %join]
 call void @observe()
 store i32 %result, ptr %out
 ret void
}
declare void @observe()
