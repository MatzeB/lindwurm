; Compare each output lane with scalar unsigned-byte by signed-byte arithmetic.
target triple = "x86_64-unknown-linux-gnu"

@unsigned_bytes = private constant [32 x i8] [
  i8 -1, i8 -1, i8 -1, i8 -1, i8 2, i8 -1, i8 -128, i8 1,
  i8 0, i8 0, i8 3, i8 4, i8 -1, i8 -1, i8 4, i8 9,
  i8 -2, i8 -3, i8 -10, i8 -20, i8 1, i8 2, i8 -1, i8 -1,
  i8 2, i8 -128, i8 0, i8 7, i8 9, i8 9, i8 -1, i8 1
], align 16
@signed_bytes = private constant [32 x i8] [
  i8 127, i8 127, i8 -128, i8 -128, i8 -127, i8 5, i8 99, i8 -7,
  i8 -1, i8 2, i8 7, i8 2, i8 -128, i8 127, i8 -5, i8 4,
  i8 126, i8 126, i8 -126, i8 -127, i8 110, i8 -50, i8 -128, i8 -128,
  i8 7, i8 -64, i8 12, i8 -9, i8 10, i8 12, i8 127, i8 1
], align 16
@failures = internal global i32 0
@ssse3 = private constant [16 x i8] c"SSSE3 PMADDUBSW\00"
@avx = private constant [14 x i8] c"AVX PMADDUBSW\00"
@avx2 = private constant [15 x i8] c"AVX2 PMADDUBSW\00"
@ok = private constant [13 x i8] c"pmaddubsw ok\00"

declare i32 @puts(ptr)
declare void @ssse3_runtime(ptr, ptr, ptr)
declare void @avx_runtime(ptr, ptr, ptr)
declare void @avx2_runtime(ptr, ptr, ptr)

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed

failed:
  call i32 @puts(ptr %name)
  %count = load i32, ptr @failures, align 4
  %more = add i32 %count, 1
  store i32 %more, ptr @failures, align 4
  br label %done

done:
  ret void
}

define internal i32 @product(i64 %index) {
  %uptr = getelementptr [32 x i8], ptr @unsigned_bytes, i64 0, i64 %index
  %sptr = getelementptr [32 x i8], ptr @signed_bytes, i64 0, i64 %index
  %ubyte = load i8, ptr %uptr, align 1
  %sbyte = load i8, ptr %sptr, align 1
  %u = zext i8 %ubyte to i32
  %s = sext i8 %sbyte to i32
  %term = mul i32 %u, %s
  ret i32 %term
}

define internal void @check_lanes(ptr %output, i64 %lanes, ptr %name) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %even = shl i64 %i, 1
  %odd = add i64 %even, 1
  %a = call i32 @product(i64 %even)
  %b = call i32 @product(i64 %odd)
  %sum = add i32 %a, %b
  %under = icmp slt i32 %sum, -32768
  %lower = select i1 %under, i32 -32768, i32 %sum
  %over = icmp sgt i32 %lower, 32767
  %expected = select i1 %over, i32 32767, i32 %lower
  %ptr = getelementptr i16, ptr %output, i64 %i
  %lane = load i16, ptr %ptr, align 2
  %actual = sext i16 %lane to i32
  %ok = icmp eq i32 %expected, %actual
  call void @check(i1 %ok, ptr %name)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %lanes
  br i1 %done, label %return, label %loop

return:
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %output = alloca [16 x i16], align 16
  call void @ssse3_runtime(ptr %output, ptr @unsigned_bytes, ptr @signed_bytes)
  call void @check_lanes(ptr %output, i64 8, ptr @ssse3)
  %use_avx = icmp sgt i32 %argc, 1
  br i1 %use_avx, label %avx, label %done

avx:
  call void @avx_runtime(ptr %output, ptr @unsigned_bytes, ptr @signed_bytes)
  call void @check_lanes(ptr %output, i64 8, ptr @avx)
  %use_avx2 = icmp sgt i32 %argc, 2
  br i1 %use_avx2, label %avx2, label %done

avx2:
  call void @avx2_runtime(ptr %output, ptr @unsigned_bytes, ptr @signed_bytes)
  call void @check_lanes(ptr %output, i64 16, ptr @avx2)
  br label %done

done:
  %result = load i32, ptr @failures, align 4
  %passed = icmp eq i32 %result, 0
  br i1 %passed, label %success, label %return

success:
  call i32 @puts(ptr @ok)
  br label %return

return:
  ret i32 %result
}
