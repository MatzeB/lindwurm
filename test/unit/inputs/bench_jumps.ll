target triple = "x86_64-unknown-linux-gnu"
define i32 @countdown(i32 %n) noinline {
entry:
  %zero = icmp eq i32 %n, 0
  br i1 %zero, label %empty, label %loop
empty:
  ret i32 0
loop:
  %i = phi i32 [ %n, %entry ], [ %next, %loop ]
  %next = sub i32 %i, 1
  %again = icmp ne i32 %next, 0
  br i1 %again, label %loop, label %exit
exit:
  ret i32 %next
}
define i32 @main() {
entry:
  %result = call i32 @countdown(i32 5)
  ret i32 %result
}
