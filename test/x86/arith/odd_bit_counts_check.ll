target triple = "x86_64-unknown-linux-gnu"

@trailing_4 = private constant [10 x i8] c"trailing4\00"
@leading_13 = private constant [10 x i8] c"leading13\00"
@trailing_97 = private constant [11 x i8] c"trailing97\00"
@leading_97 = private constant [10 x i8] c"leading97\00"
declare i32 @trailing4(i32)
declare i32 @leading13(i32)
declare i32 @trailing97(i128)
declare i32 @leading97(i128)
declare i32 @puts(ptr)

define i32 @check(i32 %actual, i32 %expected, ptr %name) {
  %ok = icmp eq i32 %actual, %expected
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %r0 = call i32 @trailing4(i32 0)
  %e0 = call i32 @check(i32 %r0, i32 4, ptr @trailing_4)
  %r1 = call i32 @trailing4(i32 24)
  %e1 = call i32 @check(i32 %r1, i32 3, ptr @trailing_4)
  %r2 = call i32 @leading13(i32 128)
  %e2 = call i32 @check(i32 %r2, i32 5, ptr @leading_13)
  %r3 = call i32 @trailing97(i128 79228162514264337593543950336)
  %e3 = call i32 @check(i32 %r3, i32 96, ptr @trailing_97)
  %r4 = call i32 @trailing97(i128 0)
  %e4 = call i32 @check(i32 %r4, i32 97, ptr @trailing_97)
  %r5 = call i32 @leading97(i128 0)
  %e5 = call i32 @check(i32 %r5, i32 97, ptr @leading_97)
  %r6 = call i32 @leading97(i128 18446744073709551616)
  %e6 = call i32 @check(i32 %r6, i32 32, ptr @leading_97)
  %a = add i32 %e0, %e1
  %b = add i32 %e2, %e3
  %c = add i32 %e4, %e5
  %d = add i32 %a, %b
  %e = add i32 %c, %e6
  %f = add i32 %d, %e
  ret i32 %f
}
