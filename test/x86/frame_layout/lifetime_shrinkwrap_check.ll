target triple = "x86_64-unknown-linux-gnu"
@calls = global i32 0
@failure = private constant [23 x i8] c"conditional frame call\00"
declare void @conditional_frame(i1)
declare i64 @conditional_contents(i1, i64)
declare i32 @puts(ptr)
define void @consume(ptr %buffer) {
  %old = load i32, ptr @calls
  %next = add i32 %old, 1
  store i32 %next, ptr @calls
  store volatile i64 123, ptr %buffer
  %last = getelementptr i64, ptr %buffer, i64 4095
  store volatile i64 456, ptr %last
  ret void
}
define i32 @main() {
  call void @conditional_frame(i1 false)
  %a = load i32, ptr @calls
  %ok0 = icmp eq i32 %a, 0
  %bad0 = call i32 @check(i1 %ok0)
  call void @conditional_frame(i1 true)
  %b = load i32, ptr @calls
  %ok1 = icmp eq i32 %b, 1
  %bad1 = call i32 @check(i1 %ok1)
  call void @conditional_frame(i1 false)
  %c = load i32, ptr @calls
  %ok2 = icmp eq i32 %c, 1
  %bad2 = call i32 @check(i1 %ok2)
  %sum = add i32 %bad0, %bad1
  %total = add i32 %sum, %bad2
  %d = call i64 @conditional_contents(i1 false, i64 77)
  %ok3 = icmp eq i64 %d, 0
  %bad3 = call i32 @check(i1 %ok3)
  %e = call i64 @conditional_contents(i1 true, i64 99)
  %ok4 = icmp eq i64 %e, 99
  %bad4 = call i32 @check(i1 %ok4)
  %more = add i32 %total, %bad3
  %final = add i32 %more, %bad4
  ret i32 %final
}
define i32 @check(i1 %ok) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr @failure)
  ret i32 1
pass:
  ret i32 0
}
