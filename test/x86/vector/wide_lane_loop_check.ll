target triple = "x86_64-unknown-linux-gnu"

@left = private constant [8 x i64] [i64 -1, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7]
@right = private constant [8 x i64] [i64 8, i64 9, i64 10, i64 11, i64 12, i64 13, i64 14, i64 15]
@failure = private constant [15 x i8] c"wide_lane_loop\00"

declare i128 @accumulate(ptr, ptr, i64)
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
  %actual = call i128 @accumulate(ptr @left, ptr @right, i64 2)
  %failed = call i32 @check(i128 %actual, i128 18446744073709551735, ptr @failure)
  ret i32 %failed
}
