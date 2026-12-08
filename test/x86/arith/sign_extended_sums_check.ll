target triple = "x86_64-unknown-linux-gnu"

@byte = private constant i8 -1
@offsets = private constant [2 x i32] [i32 -300, i32 7]
@max = private constant i32 2147483647
@sum_message = private constant [22 x i8] c"wrong widened offsets\00"
@wrap_message = private constant [22 x i8] c"wrong sign after wrap\00"

declare i32 @puts(ptr)
declare i64 @byte_plus_offsets(ptr, ptr)
declare i64 @byte_plus_wrapping_offset(ptr, ptr)

define internal i32 @check(i64 %actual, i64 %expected, ptr %message) {
  %ok = icmp eq i64 %actual, %expected
  br i1 %ok, label %pass, label %fail

pass:
  ret i32 0

fail:
  call i32 @puts(ptr %message)
  ret i32 1
}

define i32 @main() {
  %sum = call i64 @byte_plus_offsets(ptr @byte, ptr @offsets)
  %sum_fail = call i32 @check(i64 %sum, i64 217, ptr @sum_message)
  %wrap = call i64 @byte_plus_wrapping_offset(ptr @byte, ptr @max)
  %wrap_fail = call i32 @check(i64 %wrap, i64 -2147483394, ptr @wrap_message)
  %failures = add i32 %sum_fail, %wrap_fail
  ret i32 %failures
}
