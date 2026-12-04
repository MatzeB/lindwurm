target triple = "x86_64-unknown-linux-gnu"

@failure = private constant [13 x i8] c"i128 divisor\00"
declare i128 @divide_const(i128)
declare i32 @puts(ptr)

define i32 @check(i128 %actual, i128 %expected, ptr %name) {
  %ok = icmp eq i128 %actual, %expected
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %quotient = call i128 @divide_const(i128 -1)
  %failed = call i32 @check(i128 %quotient, i128 34028236692093846346337460743176821, ptr @failure)
  ret i32 %failed
}
