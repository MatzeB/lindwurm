target triple = "x86_64-unknown-linux-gnu"
@name = private constant [14 x i8] c"divrem.memory\00"
@slot = internal global i64 7
@failures = internal global i32 0
declare i64 @memory_pair(i64, i64, ptr)
declare i64 @memory_signed(i64, i64, ptr)
declare i64 @changed_divisor(i64, ptr)
declare i32 @puts(ptr)
define internal void @check(i1 %ok) {
  br i1 %ok, label %done, label %bad
bad:
  %ignore = call i32 @puts(ptr @name)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}
define i32 @main() {
  %a = call i64 @memory_pair(i64 -1, i64 13, ptr @slot)
  %aok = icmp eq i64 %a, 1418980313362273203
  call void @check(i1 %aok)
  %stored = load i64, ptr @slot
  %sok = icmp eq i64 %stored, 9
  call void @check(i1 %sok)
  %b = call i64 @memory_signed(i64 -123456, i64 17, ptr @slot)
  %bok = icmp eq i64 %b, -2
  call void @check(i1 %bok)
  %quotient = load i64, ptr @slot
  %qok = icmp eq i64 %quotient, -7262
  call void @check(i1 %qok)
  store i64 13, ptr @slot
  %c = call i64 @changed_divisor(i64 100, ptr @slot)
  %cok = icmp eq i64 %c, 6
  call void @check(i1 %cok)
  %result = load i32, ptr @failures
  ret i32 %result
}
