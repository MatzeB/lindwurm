target triple = "x86_64-unknown-linux-gnu"

@failure = private constant [19 x i8] c"constant broadcast\00"
declare i32 @puts(ptr)
declare void @ymm_period(ptr)
declare void @zmm_period(ptr)
declare void @add_vex(ptr, ptr)
declare void @add_evex(ptr, ptr)

define i1 @check_add(ptr %out, i64 %tail) {
  %start = load i32, ptr %out, align 1
  %last_ptr = getelementptr i32, ptr %out, i64 %tail
  %last = load i32, ptr %last_ptr, align 1
  %a = icmp eq i32 %start, -30
  %b = icmp eq i32 %last, -30
  %ok = and i1 %a, %b
  ret i1 %ok
}

define i32 @main() {
  %out = alloca [16 x i32], align 16
  %in = alloca [16 x i32], align 16
  store <16 x i32> splat (i32 7), ptr %in, align 16
  call void @ymm_period(ptr %out)
  %ymm = load <4 x i64>, ptr %out, align 16
  %yc = icmp eq <4 x i64> %ymm, <i64 1, i64 0, i64 1, i64 0>
  %yr = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> %yc)
  call void @zmm_period(ptr %out)
  %zmm = load <8 x i64>, ptr %out, align 16
  %zc = icmp eq <8 x i64> %zmm, <i64 1, i64 0, i64 1, i64 0, i64 1, i64 0, i64 1, i64 0>
  %zr = call i1 @llvm.vector.reduce.and.v8i1(<8 x i1> %zc)
  call void @add_vex(ptr %in, ptr %out)
  %va = call i1 @check_add(ptr %out, i64 7)
  store <16 x i32> zeroinitializer, ptr %out, align 16
  call void @add_evex(ptr %in, ptr %out)
  %ea = call i1 @check_add(ptr %out, i64 15)
  %periods = and i1 %yr, %zr
  %adds = and i1 %va, %ea
  %ok = and i1 %periods, %adds
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr @failure)
  ret i32 1
}

declare i1 @llvm.vector.reduce.and.v4i1(<4 x i1>)
declare i1 @llvm.vector.reduce.and.v8i1(<8 x i1>)
