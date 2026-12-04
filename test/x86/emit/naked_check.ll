target triple = "x86_64-unknown-linux-gnu"

@failure = private constant [19 x i8] c"naked return value\00"

declare i64 @naked_add(i64)
declare void @naked_return()
declare i32 @naked_constant()
declare i32 @puts(ptr)

define i32 @check(i1 %ok, ptr %message) {
entry:
  br i1 %ok, label %success, label %failure
success:
  ret i32 0
failure:
  call i32 @puts(ptr %message)
  ret i32 1
}

define i32 @main() {
entry:
  call void @naked_return()
  %sum = call i64 @naked_add(i64 5)
  %sum_ok = icmp eq i64 %sum, 42
  %constant = call i32 @naked_constant()
  %constant_ok = icmp eq i32 %constant, 42
  %ok = and i1 %sum_ok, %constant_ok
  %failed = call i32 @check(i1 %ok, ptr @failure)
  ret i32 %failed
}
