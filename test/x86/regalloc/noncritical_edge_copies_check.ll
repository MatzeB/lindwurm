; Check both outgoing paths, including high bits and a formerly free target register.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"
@failures = internal global i32 0
@name = private constant [12 x i8] c"edge copies\00"
declare i32 @puts(ptr)
declare i64 @edge_copy(i64, i64, i64)
declare i64 @edge_both(i64, i64, i64, i64)
declare i64 @edge_identity(i64, i64)
define internal void @check(i64 %actual, i64 %expected) {
entry:
  %ok = icmp eq i64 %actual, %expected
  br i1 %ok, label %done, label %fail
fail:
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  call i32 @puts(ptr @name)
  br label %done
done:
  ret void
}
define i32 @main() {
entry:
  %r0 = call i64 @edge_copy(i64 1234567890123, i64 -79, i64 1)
  call void @check(i64 %r0, i64 1234567890123)
  %r1 = call i64 @edge_copy(i64 1234567890123, i64 -79, i64 0)
  call void @check(i64 %r1, i64 -79)
  %r2 = call i64 @edge_both(i64 1234567890123, i64 99, i64 -79, i64 1)
  call void @check(i64 %r2, i64 1234567890123)
  %r3 = call i64 @edge_both(i64 1234567890123, i64 99, i64 -79, i64 0)
  call void @check(i64 %r3, i64 -79)
  %r4 = call i64 @edge_identity(i64 -1234567890123, i64 1)
  call void @check(i64 %r4, i64 -1234567890123)
  %r5 = call i64 @edge_identity(i64 -1234567890123, i64 0)
  call void @check(i64 %r5, i64 -1234567890123)
  %result = load i32, ptr @failures
  ret i32 %result
}
