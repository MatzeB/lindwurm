target triple = "x86_64-unknown-linux-gnu"

; PCLMUL selector 1 pairs left lanes 1, 3, 5, 7 with right lanes 0, 2, 4, 6.
; Truth table 0xca selects bits from the second operand where the first is 1.
@first = private constant [8 x i64] [i64 13, i64 9223372036854775812, i64 43, i64 4611686018427387909, i64 17, i64 19, i64 23, i64 2305843009213693965]
@second = private constant [8 x i64] [i64 17, i64 21, i64 37, i64 41, i64 33, i64 56, i64 127, i64 3]
@third = private constant [8 x i64] [i64 71, i64 93, i64 7, i64 19, i64 73, i64 999, i64 512, i64 1025]
@pclmul_expected = private constant [8 x i64] [i64 9223372036854775876, i64 8, i64 4611686018427388081, i64 9, i64 627, i64 0, i64 16140901064495858299, i64 15]
@pternlog_expected = private constant [8 x i64] [i64 67, i64 93, i64 37, i64 19, i64 73, i64 1012, i64 535, i64 1025]

@pclmul_name = private constant [12 x i8] c"wide_pclmul\00"
@pternlog_q_name = private constant [16 x i8] c"wide_pternlog_q\00"
@pternlog_d_name = private constant [16 x i8] c"wide_pternlog_d\00"

declare void @wide_pclmul(ptr, ptr, ptr)
declare void @wide_pternlog_q(ptr, ptr, ptr, ptr)
declare void @wide_pternlog_d(ptr, ptr, ptr, ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)

define i32 @check(ptr %actual, ptr %expected, ptr %name) {
  %difference = call i32 @memcmp(ptr %actual, ptr %expected, i64 64)
  %ok = icmp eq i32 %difference, 0
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %out = alloca [8 x i64], align 8
  call void @wide_pclmul(ptr %out, ptr @first, ptr @second)
  %pcl = call i32 @check(ptr %out, ptr @pclmul_expected, ptr @pclmul_name)
  call void @wide_pternlog_q(ptr %out, ptr @first, ptr @second, ptr @third)
  %pq = call i32 @check(ptr %out, ptr @pternlog_expected, ptr @pternlog_q_name)
  call void @wide_pternlog_d(ptr %out, ptr @first, ptr @second, ptr @third)
  %pd = call i32 @check(ptr %out, ptr @pternlog_expected, ptr @pternlog_d_name)
  %a = add i32 %pcl, %pq
  %b = add i32 %a, %pd
  ret i32 %b
}
