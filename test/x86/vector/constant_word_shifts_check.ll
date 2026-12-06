target triple = "x86_64-unknown-linux-gnu"

@ref_xmm_lshr = internal constant [4 x i16] [i16 15, i16 255, i16 4095, i16 43981]
declare void @xmm_lshr(ptr, ptr)
@msg_xmm_lshr = internal constant [29 x i8] c"constant word shift xmm_lshr\00"
@ref_xmm_shl = internal constant [4 x i16] [i16 49152, i16 32768, i16 65520, i16 43981]
declare void @xmm_shl(ptr, ptr)
@msg_xmm_shl = internal constant [28 x i8] c"constant word shift xmm_shl\00"
@in_xmm = internal constant [4 x i16] [i16 65244, i16 65408, i16 65535, i16 43981]
@ref_ymm_lshr = internal constant [16 x i16] [i16 32622, i16 16352, i16 8191, i16 2748, i16 0, i16 512, i16 511, i16 127, i16 48879, i16 64, i16 31, i16 31, i16 13, i16 0, i16 2, i16 0]
declare void @ymm_lshr(ptr, ptr)
@msg_ymm_lshr = internal constant [29 x i8] c"constant word shift ymm_lshr\00"
@ref_ymm_shl = internal constant [16 x i16] [i16 64952, i16 65024, i16 65528, i16 48336, i16 0, i16 0, i16 65408, i16 61440, i16 48879, i16 0, i16 64512, i16 63488, i16 53248, i16 32768, i16 0, i16 32768]
declare void @ymm_shl(ptr, ptr)
@msg_ymm_shl = internal constant [28 x i8] c"constant word shift ymm_shl\00"
@in_ymm = internal constant [16 x i16] [i16 65244, i16 65408, i16 65535, i16 43981, i16 0, i16 32768, i16 65535, i16 32752, i16 48879, i16 32768, i16 32767, i16 65535, i16 56797, i16 4660, i16 32768, i16 16399]
@ref_bw_lshr = internal constant [8 x i16] [i16 15, i16 255, i16 4095, i16 43981, i16 0, i16 512, i16 1, i16 16376]
declare void @bw_lshr(ptr, ptr)
@msg_bw_lshr = internal constant [28 x i8] c"constant word shift bw_lshr\00"
@ref_bw_shl = internal constant [8 x i16] [i16 49152, i16 32768, i16 65520, i16 43981, i16 0, i16 0, i16 32768, i16 65504]
declare void @bw_shl(ptr, ptr)
@msg_bw_shl = internal constant [27 x i8] c"constant word shift bw_shl\00"
@in_bw = internal constant [8 x i16] [i16 65244, i16 65408, i16 65535, i16 43981, i16 0, i16 32768, i16 65535, i16 32752]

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
  %out = alloca [32 x i8], align 32
  call void @xmm_lshr(ptr @in_xmm, ptr %out)
  %cmp_xmm_lshr = call i32 @memcmp(ptr %out, ptr @ref_xmm_lshr, i64 8)
  %ok_xmm_lshr = icmp eq i32 %cmp_xmm_lshr, 0
  call void @check(i1 %ok_xmm_lshr, ptr @msg_xmm_lshr)
  call void @xmm_shl(ptr @in_xmm, ptr %out)
  %cmp_xmm_shl = call i32 @memcmp(ptr %out, ptr @ref_xmm_shl, i64 8)
  %ok_xmm_shl = icmp eq i32 %cmp_xmm_shl, 0
  call void @check(i1 %ok_xmm_shl, ptr @msg_xmm_shl)
  call void @ymm_lshr(ptr @in_ymm, ptr %out)
  %cmp_ymm_lshr = call i32 @memcmp(ptr %out, ptr @ref_ymm_lshr, i64 32)
  %ok_ymm_lshr = icmp eq i32 %cmp_ymm_lshr, 0
  call void @check(i1 %ok_ymm_lshr, ptr @msg_ymm_lshr)
  call void @ymm_shl(ptr @in_ymm, ptr %out)
  %cmp_ymm_shl = call i32 @memcmp(ptr %out, ptr @ref_ymm_shl, i64 32)
  %ok_ymm_shl = icmp eq i32 %cmp_ymm_shl, 0
  call void @check(i1 %ok_ymm_shl, ptr @msg_ymm_shl)
  call void @bw_lshr(ptr @in_bw, ptr %out)
  %cmp_bw_lshr = call i32 @memcmp(ptr %out, ptr @ref_bw_lshr, i64 16)
  %ok_bw_lshr = icmp eq i32 %cmp_bw_lshr, 0
  call void @check(i1 %ok_bw_lshr, ptr @msg_bw_lshr)
  call void @bw_shl(ptr @in_bw, ptr %out)
  %cmp_bw_shl = call i32 @memcmp(ptr %out, ptr @ref_bw_shl, i64 16)
  %ok_bw_shl = icmp eq i32 %cmp_bw_shl, 0
  call void @check(i1 %ok_bw_shl, ptr @msg_bw_shl)
  %result = load i32, ptr @failures
  ret i32 %result
}
