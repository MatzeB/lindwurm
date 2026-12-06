target triple = "x86_64-unknown-linux-gnu"

@source = internal constant [16 x i16] [i16 786, i16 17767, i16 35243, i16 52719, i16 65408, i16 32512, i16 32799, i16 65535, i16 17084, i16 23091, i16 32766, i16 30292, i16 37159, i16 3284, i16 11178, i16 65535]
@expected = internal constant [16 x i8] [i8 18, i8 103, i8 171, i8 239, i8 128, i8 0, i8 31, i8 255, i8 188, i8 51, i8 254, i8 84, i8 39, i8 212, i8 170, i8 255]
@high_bytes = internal constant [8 x i8] [i8 3, i8 69, i8 137, i8 205, i8 255, i8 127, i8 128, i8 255]
@msg_narrow_xmm = internal constant [24 x i8] c"word to byte narrow_xmm\00"
declare void @narrow_xmm(ptr, ptr)
@msg_narrow_ymm = internal constant [24 x i8] c"word to byte narrow_ymm\00"
declare void @narrow_ymm(ptr, ptr)
@msg_narrow_bw = internal constant [23 x i8] c"word to byte narrow_bw\00"
declare void @narrow_bw(ptr, ptr)
@msg_narrow_unsigned = internal constant [29 x i8] c"word to byte narrow_unsigned\00"
declare void @narrow_unsigned(ptr, ptr)

@failures = internal global i32 0
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)

define internal void @check(i1 %ok, ptr %msg) {
  br i1 %ok, label %done, label %fail
fail:
  %count = load i32, ptr @failures
  %next = add i32 %count, 1
  store i32 %next, ptr @failures
  call i32 @puts(ptr %msg)
  br label %done
done:
  ret void
}

define i32 @main() {
  %out = alloca [16 x i8], align 16
  call void @narrow_xmm(ptr @source, ptr %out)
  %cmp_narrow_xmm = call i32 @memcmp(ptr %out, ptr @expected, i64 8)
  %ok_narrow_xmm = icmp eq i32 %cmp_narrow_xmm, 0
  call void @check(i1 %ok_narrow_xmm, ptr @msg_narrow_xmm)
  call void @narrow_ymm(ptr @source, ptr %out)
  %cmp_narrow_ymm = call i32 @memcmp(ptr %out, ptr @expected, i64 16)
  %ok_narrow_ymm = icmp eq i32 %cmp_narrow_ymm, 0
  call void @check(i1 %ok_narrow_ymm, ptr @msg_narrow_ymm)
  call void @narrow_bw(ptr @source, ptr %out)
  %cmp_narrow_bw = call i32 @memcmp(ptr %out, ptr @expected, i64 16)
  %ok_narrow_bw = icmp eq i32 %cmp_narrow_bw, 0
  call void @check(i1 %ok_narrow_bw, ptr @msg_narrow_bw)
  call void @narrow_unsigned(ptr @source, ptr %out)
  %cmp_narrow_unsigned = call i32 @memcmp(ptr %out, ptr @high_bytes, i64 8)
  %ok_narrow_unsigned = icmp eq i32 %cmp_narrow_unsigned, 0
  call void @check(i1 %ok_narrow_unsigned, ptr @msg_narrow_unsigned)
  %result = load i32, ptr @failures
  ret i32 %result
}
