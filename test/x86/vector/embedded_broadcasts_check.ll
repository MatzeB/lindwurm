; Checks embedded_broadcasts.ll lane by lane against scalar arithmetic,
; with NaN payloads (quiet and signaling) and signed zeros in the
; broadcast scalar and among the lanes. Where the result is NaN, it must
; be one of the NaN inputs, quieted; otherwise the bits must be equal.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @puts(ptr)
@xf = private global [16 x i32] [i32 1069547520, i32 -2147483648, i32 0, i32 -1072693248, i32 2137108966, i32 71362, i32 2139095040, i32 2143333325, i32 1056964608, i32 0, i32 -2147483648, i32 1073741824, i32 -1082130432, i32 1120403456, i32 -1067450368, i32 1086324736]
@yf = private global [16 x i32] [i32 1048576000, i32 -2147483648, i32 1065353216, i32 0, i32 -1077936128, i32 1073741824, i32 -2147483648, i32 1082130432, i32 1048576000, i32 -2147483648, i32 1065353216, i32 0, i32 -1077936128, i32 1073741824, i32 -2147483648, i32 1082130432]
@xd = private global [8 x i64] [i64 4609434218613702656, i64 -9223372036854775808, i64 0, i64 -4611123068473966592, i64 5182576905729208970, i64 4008604054463141788, i64 9218868437227405312, i64 9221120237052349935]
@yd = private global [8 x i64] [i64 4598175219545276416, i64 -9223372036854775808, i64 4607182418800017408, i64 0, i64 -4613937818241073152, i64 4611686018427387904, i64 -9223372036854775808, i64 4616189618054758400]
@bf = private global [7 x i32] [i32 0, i32 -2147483648, i32 1067450368, i32 2143363909, i32 2139169605, i32 2139095040, i32 -1069547520]
@bd = private global [7 x i64] [i64 0, i64 -9223372036854775808, i64 4608308318706860032, i64 9221120237041165125, i64 9218868437227479877, i64 9218868437227405312, i64 -4609434218613702656]
@xi32 = private global [16 x i32] [i32 0, i32 1, i32 -1, i32 7, i32 2147483647, i32 -2147483648, i32 12345, i32 -99, i32 3, i32 5, i32 -5, i32 1048576, i32 42, i32 -42, i32 100, i32 8]
@yi32 = private global [16 x i32] [i32 11, i32 -12, i32 13, i32 -14, i32 15, i32 -16, i32 17, i32 -18, i32 11, i32 -12, i32 13, i32 -14, i32 15, i32 -16, i32 17, i32 -18]
@xi64 = private global [8 x i64] [i64 0, i64 1, i64 -1, i64 7, i64 9223372036854775807, i64 -9223372036854775808, i64 123456789012, i64 -99]
@yi64 = private global [8 x i64] [i64 11, i64 -12, i64 13, i64 -14, i64 15, i64 -16, i64 17, i64 -18]
@bi32 = private global [7 x i32] [i32 0, i32 1, i32 -1, i32 7, i32 -2147483648, i32 2147483647, i32 12345]
@bi64 = private global [7 x i64] [i64 0, i64 1, i64 -1, i64 7, i64 -9223372036854775808, i64 9223372036854775807, i64 123456789012]
@out = private global [64 x i8] zeroinitializer
declare float @llvm.fma.f32(float, float, float)
declare double @llvm.fma.f64(double, double, double)
declare i32 @llvm.smin.i32(i32, i32)
declare i64 @llvm.smin.i64(i64, i64)
declare i32 @llvm.umax.i32(i32, i32)
declare i64 @llvm.umax.i64(i64, i64)

define void @report(ptr %failures, ptr %name) {
  call i32 @puts(ptr %name)
  %f = load i32, ptr %failures
  %g = add i32 %f, 1
  store i32 %g, ptr %failures
  ret void
}

; Whether the float result bits %r are right for the expected %e, where the
; inputs were %a and %b: equal bits, or NaN where %e is and then one of the
; NaN inputs with its quiet bit set.
define i1 @float_ok(i32 %r, i32 %e, i32 %a, i32 %b) {
  %same = icmp eq i32 %r, %e
  %ef = bitcast i32 %e to float
  %enan = fcmp uno float %ef, 0.0
  %qa = or i32 %a, 4194304
  %qb = or i32 %b, 4194304
  %ra = icmp eq i32 %r, %qa
  %rb = icmp eq i32 %r, %qb
  %either = or i1 %ra, %rb
  %nan_ok = and i1 %enan, %either
  %ok = or i1 %same, %nan_ok
  ret i1 %ok
}

define i1 @double_ok(i64 %r, i64 %e, i64 %a, i64 %b) {
  %same = icmp eq i64 %r, %e
  %ef = bitcast i64 %e to double
  %enan = fcmp uno double %ef, 0.0
  %qa = or i64 %a, 2251799813685248
  %qb = or i64 %b, 2251799813685248
  %ra = icmp eq i64 %r, %qa
  %rb = icmp eq i64 %r, %qb
  %either = or i1 %ra, %rb
  %nan_ok = and i1 %enan, %either
  %ok = or i1 %same, %nan_ok
  ret i1 %ok
}

declare void @fadd_float4(ptr, ptr, ptr, ptr)
@name_fadd_float4 = private constant [12 x i8] c"fadd_float4\00"
define void @check_fadd_float4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fadd_float4(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fadd float %x, %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fadd_float4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fsub_float4(ptr, ptr, ptr, ptr)
@name_fsub_float4 = private constant [12 x i8] c"fsub_float4\00"
define void @check_fsub_float4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fsub_float4(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fsub float %x, %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fsub_float4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @rsub_float4(ptr, ptr, ptr, ptr)
@name_rsub_float4 = private constant [12 x i8] c"rsub_float4\00"
define void @check_rsub_float4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @rsub_float4(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fsub float %b, %x
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_rsub_float4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fmul_float4(ptr, ptr, ptr, ptr)
@name_fmul_float4 = private constant [12 x i8] c"fmul_float4\00"
define void @check_fmul_float4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fmul_float4(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fmul float %b, %x
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fmul_float4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fdiv_float4(ptr, ptr, ptr, ptr)
@name_fdiv_float4 = private constant [12 x i8] c"fdiv_float4\00"
define void @check_fdiv_float4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fdiv_float4(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fdiv float %x, %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fdiv_float4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @min_float4(ptr, ptr, ptr, ptr)
@name_min_float4 = private constant [11 x i8] c"min_float4\00"
define void @check_min_float4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @min_float4(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %cc = fcmp olt float %x, %b
  %e = select i1 %cc, float %x, float %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_min_float4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @max_float4(ptr, ptr, ptr, ptr)
@name_max_float4 = private constant [11 x i8] c"max_float4\00"
define void @check_max_float4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @max_float4(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %cc = fcmp ogt float %x, %b
  %e = select i1 %cc, float %x, float %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_max_float4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_factor_float4(ptr, ptr, ptr, ptr)
@name_fma_factor_float4 = private constant [18 x i8] c"fma_factor_float4\00"
define void @check_fma_factor_float4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fma_factor_float4(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = call float @llvm.fma.f32(float %x, float %b, float %y)
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_factor_float4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_first_float4(ptr, ptr, ptr, ptr)
@name_fma_first_float4 = private constant [17 x i8] c"fma_first_float4\00"
define void @check_fma_first_float4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fma_first_float4(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = call float @llvm.fma.f32(float %b, float %x, float %y)
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_first_float4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_addend_float4(ptr, ptr, ptr, ptr)
@name_fma_addend_float4 = private constant [18 x i8] c"fma_addend_float4\00"
define void @check_fma_addend_float4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fma_addend_float4(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = call float @llvm.fma.f32(float %x, float %y, float %b)
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_addend_float4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fms_float4(ptr, ptr, ptr, ptr)
@name_fms_float4 = private constant [11 x i8] c"fms_float4\00"
define void @check_fms_float4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fms_float4(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %nb = fneg float %b
  %e = call float @llvm.fma.f32(float %x, float %y, float %nb)
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fms_float4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fadd_float8(ptr, ptr, ptr, ptr)
@name_fadd_float8 = private constant [12 x i8] c"fadd_float8\00"
define void @check_fadd_float8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fadd_float8(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fadd float %x, %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fadd_float8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fsub_float8(ptr, ptr, ptr, ptr)
@name_fsub_float8 = private constant [12 x i8] c"fsub_float8\00"
define void @check_fsub_float8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fsub_float8(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fsub float %x, %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fsub_float8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @rsub_float8(ptr, ptr, ptr, ptr)
@name_rsub_float8 = private constant [12 x i8] c"rsub_float8\00"
define void @check_rsub_float8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @rsub_float8(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fsub float %b, %x
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_rsub_float8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fmul_float8(ptr, ptr, ptr, ptr)
@name_fmul_float8 = private constant [12 x i8] c"fmul_float8\00"
define void @check_fmul_float8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fmul_float8(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fmul float %b, %x
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fmul_float8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fdiv_float8(ptr, ptr, ptr, ptr)
@name_fdiv_float8 = private constant [12 x i8] c"fdiv_float8\00"
define void @check_fdiv_float8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fdiv_float8(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fdiv float %x, %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fdiv_float8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @min_float8(ptr, ptr, ptr, ptr)
@name_min_float8 = private constant [11 x i8] c"min_float8\00"
define void @check_min_float8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @min_float8(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %cc = fcmp olt float %x, %b
  %e = select i1 %cc, float %x, float %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_min_float8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @max_float8(ptr, ptr, ptr, ptr)
@name_max_float8 = private constant [11 x i8] c"max_float8\00"
define void @check_max_float8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @max_float8(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %cc = fcmp ogt float %x, %b
  %e = select i1 %cc, float %x, float %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_max_float8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_factor_float8(ptr, ptr, ptr, ptr)
@name_fma_factor_float8 = private constant [18 x i8] c"fma_factor_float8\00"
define void @check_fma_factor_float8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fma_factor_float8(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = call float @llvm.fma.f32(float %x, float %b, float %y)
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_factor_float8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_first_float8(ptr, ptr, ptr, ptr)
@name_fma_first_float8 = private constant [17 x i8] c"fma_first_float8\00"
define void @check_fma_first_float8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fma_first_float8(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = call float @llvm.fma.f32(float %b, float %x, float %y)
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_first_float8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_addend_float8(ptr, ptr, ptr, ptr)
@name_fma_addend_float8 = private constant [18 x i8] c"fma_addend_float8\00"
define void @check_fma_addend_float8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fma_addend_float8(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = call float @llvm.fma.f32(float %x, float %y, float %b)
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_addend_float8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fms_float8(ptr, ptr, ptr, ptr)
@name_fms_float8 = private constant [11 x i8] c"fms_float8\00"
define void @check_fms_float8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fms_float8(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %nb = fneg float %b
  %e = call float @llvm.fma.f32(float %x, float %y, float %nb)
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fms_float8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fadd_float16(ptr, ptr, ptr, ptr)
@name_fadd_float16 = private constant [13 x i8] c"fadd_float16\00"
define void @check_fadd_float16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fadd_float16(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fadd float %x, %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fadd_float16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fsub_float16(ptr, ptr, ptr, ptr)
@name_fsub_float16 = private constant [13 x i8] c"fsub_float16\00"
define void @check_fsub_float16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fsub_float16(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fsub float %x, %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fsub_float16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @rsub_float16(ptr, ptr, ptr, ptr)
@name_rsub_float16 = private constant [13 x i8] c"rsub_float16\00"
define void @check_rsub_float16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @rsub_float16(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fsub float %b, %x
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_rsub_float16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fmul_float16(ptr, ptr, ptr, ptr)
@name_fmul_float16 = private constant [13 x i8] c"fmul_float16\00"
define void @check_fmul_float16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fmul_float16(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fmul float %b, %x
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fmul_float16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fdiv_float16(ptr, ptr, ptr, ptr)
@name_fdiv_float16 = private constant [13 x i8] c"fdiv_float16\00"
define void @check_fdiv_float16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fdiv_float16(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = fdiv float %x, %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fdiv_float16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @min_float16(ptr, ptr, ptr, ptr)
@name_min_float16 = private constant [12 x i8] c"min_float16\00"
define void @check_min_float16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @min_float16(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %cc = fcmp olt float %x, %b
  %e = select i1 %cc, float %x, float %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_min_float16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @max_float16(ptr, ptr, ptr, ptr)
@name_max_float16 = private constant [12 x i8] c"max_float16\00"
define void @check_max_float16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @max_float16(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %cc = fcmp ogt float %x, %b
  %e = select i1 %cc, float %x, float %b
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_max_float16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_factor_float16(ptr, ptr, ptr, ptr)
@name_fma_factor_float16 = private constant [19 x i8] c"fma_factor_float16\00"
define void @check_fma_factor_float16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fma_factor_float16(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = call float @llvm.fma.f32(float %x, float %b, float %y)
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_factor_float16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_first_float16(ptr, ptr, ptr, ptr)
@name_fma_first_float16 = private constant [18 x i8] c"fma_first_float16\00"
define void @check_fma_first_float16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fma_first_float16(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = call float @llvm.fma.f32(float %b, float %x, float %y)
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_first_float16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_addend_float16(ptr, ptr, ptr, ptr)
@name_fma_addend_float16 = private constant [19 x i8] c"fma_addend_float16\00"
define void @check_fma_addend_float16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fma_addend_float16(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %e = call float @llvm.fma.f32(float %x, float %y, float %b)
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_addend_float16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fms_float16(ptr, ptr, ptr, ptr)
@name_fms_float16 = private constant [12 x i8] c"fms_float16\00"
define void @check_fms_float16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bf, i64 %j
  call void @fms_float16(ptr %bp, ptr @xf, ptr @yf, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xf, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yf, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = bitcast i32 %xbits to float
  %y = bitcast i32 %ybits to float
  %b = bitcast i32 %bbits to float
  %nb = fneg float %b
  %e = call float @llvm.fma.f32(float %x, float %y, float %nb)
  %ebits = bitcast float %e to i32
  %ok = call i1 @float_ok(i32 %rbits, i32 %ebits, i32 %xbits, i32 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fms_float16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fadd_double2(ptr, ptr, ptr, ptr)
@name_fadd_double2 = private constant [13 x i8] c"fadd_double2\00"
define void @check_fadd_double2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fadd_double2(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fadd double %x, %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fadd_double2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fsub_double2(ptr, ptr, ptr, ptr)
@name_fsub_double2 = private constant [13 x i8] c"fsub_double2\00"
define void @check_fsub_double2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fsub_double2(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fsub double %x, %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fsub_double2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @rsub_double2(ptr, ptr, ptr, ptr)
@name_rsub_double2 = private constant [13 x i8] c"rsub_double2\00"
define void @check_rsub_double2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @rsub_double2(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fsub double %b, %x
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_rsub_double2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fmul_double2(ptr, ptr, ptr, ptr)
@name_fmul_double2 = private constant [13 x i8] c"fmul_double2\00"
define void @check_fmul_double2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fmul_double2(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fmul double %b, %x
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fmul_double2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fdiv_double2(ptr, ptr, ptr, ptr)
@name_fdiv_double2 = private constant [13 x i8] c"fdiv_double2\00"
define void @check_fdiv_double2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fdiv_double2(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fdiv double %x, %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fdiv_double2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @min_double2(ptr, ptr, ptr, ptr)
@name_min_double2 = private constant [12 x i8] c"min_double2\00"
define void @check_min_double2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @min_double2(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %cc = fcmp olt double %x, %b
  %e = select i1 %cc, double %x, double %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_min_double2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @max_double2(ptr, ptr, ptr, ptr)
@name_max_double2 = private constant [12 x i8] c"max_double2\00"
define void @check_max_double2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @max_double2(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %cc = fcmp ogt double %x, %b
  %e = select i1 %cc, double %x, double %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_max_double2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_factor_double2(ptr, ptr, ptr, ptr)
@name_fma_factor_double2 = private constant [19 x i8] c"fma_factor_double2\00"
define void @check_fma_factor_double2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fma_factor_double2(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = call double @llvm.fma.f64(double %x, double %b, double %y)
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_factor_double2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_first_double2(ptr, ptr, ptr, ptr)
@name_fma_first_double2 = private constant [18 x i8] c"fma_first_double2\00"
define void @check_fma_first_double2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fma_first_double2(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = call double @llvm.fma.f64(double %b, double %x, double %y)
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_first_double2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_addend_double2(ptr, ptr, ptr, ptr)
@name_fma_addend_double2 = private constant [19 x i8] c"fma_addend_double2\00"
define void @check_fma_addend_double2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fma_addend_double2(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = call double @llvm.fma.f64(double %x, double %y, double %b)
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_addend_double2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fms_double2(ptr, ptr, ptr, ptr)
@name_fms_double2 = private constant [12 x i8] c"fms_double2\00"
define void @check_fms_double2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fms_double2(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %nb = fneg double %b
  %e = call double @llvm.fma.f64(double %x, double %y, double %nb)
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fms_double2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fadd_double4(ptr, ptr, ptr, ptr)
@name_fadd_double4 = private constant [13 x i8] c"fadd_double4\00"
define void @check_fadd_double4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fadd_double4(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fadd double %x, %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fadd_double4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fsub_double4(ptr, ptr, ptr, ptr)
@name_fsub_double4 = private constant [13 x i8] c"fsub_double4\00"
define void @check_fsub_double4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fsub_double4(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fsub double %x, %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fsub_double4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @rsub_double4(ptr, ptr, ptr, ptr)
@name_rsub_double4 = private constant [13 x i8] c"rsub_double4\00"
define void @check_rsub_double4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @rsub_double4(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fsub double %b, %x
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_rsub_double4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fmul_double4(ptr, ptr, ptr, ptr)
@name_fmul_double4 = private constant [13 x i8] c"fmul_double4\00"
define void @check_fmul_double4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fmul_double4(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fmul double %b, %x
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fmul_double4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fdiv_double4(ptr, ptr, ptr, ptr)
@name_fdiv_double4 = private constant [13 x i8] c"fdiv_double4\00"
define void @check_fdiv_double4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fdiv_double4(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fdiv double %x, %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fdiv_double4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @min_double4(ptr, ptr, ptr, ptr)
@name_min_double4 = private constant [12 x i8] c"min_double4\00"
define void @check_min_double4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @min_double4(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %cc = fcmp olt double %x, %b
  %e = select i1 %cc, double %x, double %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_min_double4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @max_double4(ptr, ptr, ptr, ptr)
@name_max_double4 = private constant [12 x i8] c"max_double4\00"
define void @check_max_double4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @max_double4(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %cc = fcmp ogt double %x, %b
  %e = select i1 %cc, double %x, double %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_max_double4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_factor_double4(ptr, ptr, ptr, ptr)
@name_fma_factor_double4 = private constant [19 x i8] c"fma_factor_double4\00"
define void @check_fma_factor_double4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fma_factor_double4(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = call double @llvm.fma.f64(double %x, double %b, double %y)
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_factor_double4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_first_double4(ptr, ptr, ptr, ptr)
@name_fma_first_double4 = private constant [18 x i8] c"fma_first_double4\00"
define void @check_fma_first_double4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fma_first_double4(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = call double @llvm.fma.f64(double %b, double %x, double %y)
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_first_double4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_addend_double4(ptr, ptr, ptr, ptr)
@name_fma_addend_double4 = private constant [19 x i8] c"fma_addend_double4\00"
define void @check_fma_addend_double4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fma_addend_double4(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = call double @llvm.fma.f64(double %x, double %y, double %b)
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_addend_double4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fms_double4(ptr, ptr, ptr, ptr)
@name_fms_double4 = private constant [12 x i8] c"fms_double4\00"
define void @check_fms_double4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fms_double4(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %nb = fneg double %b
  %e = call double @llvm.fma.f64(double %x, double %y, double %nb)
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fms_double4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fadd_double8(ptr, ptr, ptr, ptr)
@name_fadd_double8 = private constant [13 x i8] c"fadd_double8\00"
define void @check_fadd_double8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fadd_double8(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fadd double %x, %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fadd_double8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fsub_double8(ptr, ptr, ptr, ptr)
@name_fsub_double8 = private constant [13 x i8] c"fsub_double8\00"
define void @check_fsub_double8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fsub_double8(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fsub double %x, %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fsub_double8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @rsub_double8(ptr, ptr, ptr, ptr)
@name_rsub_double8 = private constant [13 x i8] c"rsub_double8\00"
define void @check_rsub_double8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @rsub_double8(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fsub double %b, %x
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_rsub_double8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fmul_double8(ptr, ptr, ptr, ptr)
@name_fmul_double8 = private constant [13 x i8] c"fmul_double8\00"
define void @check_fmul_double8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fmul_double8(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fmul double %b, %x
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fmul_double8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fdiv_double8(ptr, ptr, ptr, ptr)
@name_fdiv_double8 = private constant [13 x i8] c"fdiv_double8\00"
define void @check_fdiv_double8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fdiv_double8(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = fdiv double %x, %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fdiv_double8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @min_double8(ptr, ptr, ptr, ptr)
@name_min_double8 = private constant [12 x i8] c"min_double8\00"
define void @check_min_double8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @min_double8(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %cc = fcmp olt double %x, %b
  %e = select i1 %cc, double %x, double %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_min_double8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @max_double8(ptr, ptr, ptr, ptr)
@name_max_double8 = private constant [12 x i8] c"max_double8\00"
define void @check_max_double8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @max_double8(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %cc = fcmp ogt double %x, %b
  %e = select i1 %cc, double %x, double %b
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_max_double8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_factor_double8(ptr, ptr, ptr, ptr)
@name_fma_factor_double8 = private constant [19 x i8] c"fma_factor_double8\00"
define void @check_fma_factor_double8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fma_factor_double8(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = call double @llvm.fma.f64(double %x, double %b, double %y)
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_factor_double8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_first_double8(ptr, ptr, ptr, ptr)
@name_fma_first_double8 = private constant [18 x i8] c"fma_first_double8\00"
define void @check_fma_first_double8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fma_first_double8(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = call double @llvm.fma.f64(double %b, double %x, double %y)
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_first_double8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fma_addend_double8(ptr, ptr, ptr, ptr)
@name_fma_addend_double8 = private constant [19 x i8] c"fma_addend_double8\00"
define void @check_fma_addend_double8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fma_addend_double8(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %e = call double @llvm.fma.f64(double %x, double %y, double %b)
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fma_addend_double8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @fms_double8(ptr, ptr, ptr, ptr)
@name_fms_double8 = private constant [12 x i8] c"fms_double8\00"
define void @check_fms_double8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bd, i64 %j
  call void @fms_double8(ptr %bp, ptr @xd, ptr @yd, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xd, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yd, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = bitcast i64 %xbits to double
  %y = bitcast i64 %ybits to double
  %b = bitcast i64 %bbits to double
  %nb = fneg double %b
  %e = call double @llvm.fma.f64(double %x, double %y, double %nb)
  %ebits = bitcast double %e to i64
  %ok = call i1 @double_ok(i64 %rbits, i64 %ebits, i64 %xbits, i64 %bbits)
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_fms_double8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @add_i32x4(ptr, ptr, ptr, ptr)
@name_add_i32x4 = private constant [10 x i8] c"add_i32x4\00"
define void @check_add_i32x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @add_i32x4(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = add i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_add_i32x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @sub_i32x4(ptr, ptr, ptr, ptr)
@name_sub_i32x4 = private constant [10 x i8] c"sub_i32x4\00"
define void @check_sub_i32x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @sub_i32x4(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = sub i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_sub_i32x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @rsub_i32x4(ptr, ptr, ptr, ptr)
@name_rsub_i32x4 = private constant [11 x i8] c"rsub_i32x4\00"
define void @check_rsub_i32x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @rsub_i32x4(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = sub i32 %b, %x
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_rsub_i32x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @and_i32x4(ptr, ptr, ptr, ptr)
@name_and_i32x4 = private constant [10 x i8] c"and_i32x4\00"
define void @check_and_i32x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @and_i32x4(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = and i32 %b, %x
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_and_i32x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @or_i32x4(ptr, ptr, ptr, ptr)
@name_or_i32x4 = private constant [9 x i8] c"or_i32x4\00"
define void @check_or_i32x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @or_i32x4(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = or i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_or_i32x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @xor_i32x4(ptr, ptr, ptr, ptr)
@name_xor_i32x4 = private constant [10 x i8] c"xor_i32x4\00"
define void @check_xor_i32x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @xor_i32x4(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = xor i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_xor_i32x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @mul_i32x4(ptr, ptr, ptr, ptr)
@name_mul_i32x4 = private constant [10 x i8] c"mul_i32x4\00"
define void @check_mul_i32x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @mul_i32x4(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = mul i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_mul_i32x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @smin_i32x4(ptr, ptr, ptr, ptr)
@name_smin_i32x4 = private constant [11 x i8] c"smin_i32x4\00"
define void @check_smin_i32x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @smin_i32x4(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = call i32 @llvm.smin.i32(i32 %x, i32 %b)
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_smin_i32x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @umax_i32x4(ptr, ptr, ptr, ptr)
@name_umax_i32x4 = private constant [11 x i8] c"umax_i32x4\00"
define void @check_umax_i32x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @umax_i32x4(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = call i32 @llvm.umax.i32(i32 %b, i32 %x)
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_umax_i32x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_gt_i32x4(ptr, ptr, ptr, ptr)
@name_select_gt_i32x4 = private constant [16 x i8] c"select_gt_i32x4\00"
define void @check_select_gt_i32x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @select_gt_i32x4(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %cc = icmp sgt i32 %x, %b
  %e = select i1 %cc, i32 %x, i32 %y
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_gt_i32x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_eq_i32x4(ptr, ptr, ptr, ptr)
@name_select_eq_i32x4 = private constant [16 x i8] c"select_eq_i32x4\00"
define void @check_select_eq_i32x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @select_eq_i32x4(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %cc = icmp eq i32 %b, %x
  %e = select i1 %cc, i32 %y, i32 %x
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_eq_i32x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_bgt_i32x4(ptr, ptr, ptr, ptr)
@name_select_bgt_i32x4 = private constant [17 x i8] c"select_bgt_i32x4\00"
define void @check_select_bgt_i32x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @select_bgt_i32x4(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %cc = icmp sgt i32 %b, %x
  %e = select i1 %cc, i32 %x, i32 %y
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_bgt_i32x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_ule_i32x4(ptr, ptr, ptr, ptr)
@name_select_ule_i32x4 = private constant [17 x i8] c"select_ule_i32x4\00"
define void @check_select_ule_i32x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @select_ule_i32x4(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %cc = icmp ule i32 %b, %x
  %e = select i1 %cc, i32 %x, i32 %y
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_ule_i32x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @add_i32x8(ptr, ptr, ptr, ptr)
@name_add_i32x8 = private constant [10 x i8] c"add_i32x8\00"
define void @check_add_i32x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @add_i32x8(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = add i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_add_i32x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @sub_i32x8(ptr, ptr, ptr, ptr)
@name_sub_i32x8 = private constant [10 x i8] c"sub_i32x8\00"
define void @check_sub_i32x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @sub_i32x8(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = sub i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_sub_i32x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @rsub_i32x8(ptr, ptr, ptr, ptr)
@name_rsub_i32x8 = private constant [11 x i8] c"rsub_i32x8\00"
define void @check_rsub_i32x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @rsub_i32x8(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = sub i32 %b, %x
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_rsub_i32x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @and_i32x8(ptr, ptr, ptr, ptr)
@name_and_i32x8 = private constant [10 x i8] c"and_i32x8\00"
define void @check_and_i32x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @and_i32x8(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = and i32 %b, %x
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_and_i32x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @or_i32x8(ptr, ptr, ptr, ptr)
@name_or_i32x8 = private constant [9 x i8] c"or_i32x8\00"
define void @check_or_i32x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @or_i32x8(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = or i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_or_i32x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @xor_i32x8(ptr, ptr, ptr, ptr)
@name_xor_i32x8 = private constant [10 x i8] c"xor_i32x8\00"
define void @check_xor_i32x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @xor_i32x8(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = xor i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_xor_i32x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @mul_i32x8(ptr, ptr, ptr, ptr)
@name_mul_i32x8 = private constant [10 x i8] c"mul_i32x8\00"
define void @check_mul_i32x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @mul_i32x8(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = mul i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_mul_i32x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @smin_i32x8(ptr, ptr, ptr, ptr)
@name_smin_i32x8 = private constant [11 x i8] c"smin_i32x8\00"
define void @check_smin_i32x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @smin_i32x8(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = call i32 @llvm.smin.i32(i32 %x, i32 %b)
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_smin_i32x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @umax_i32x8(ptr, ptr, ptr, ptr)
@name_umax_i32x8 = private constant [11 x i8] c"umax_i32x8\00"
define void @check_umax_i32x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @umax_i32x8(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = call i32 @llvm.umax.i32(i32 %b, i32 %x)
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_umax_i32x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_gt_i32x8(ptr, ptr, ptr, ptr)
@name_select_gt_i32x8 = private constant [16 x i8] c"select_gt_i32x8\00"
define void @check_select_gt_i32x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @select_gt_i32x8(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %cc = icmp sgt i32 %x, %b
  %e = select i1 %cc, i32 %x, i32 %y
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_gt_i32x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_eq_i32x8(ptr, ptr, ptr, ptr)
@name_select_eq_i32x8 = private constant [16 x i8] c"select_eq_i32x8\00"
define void @check_select_eq_i32x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @select_eq_i32x8(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %cc = icmp eq i32 %b, %x
  %e = select i1 %cc, i32 %y, i32 %x
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_eq_i32x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_bgt_i32x8(ptr, ptr, ptr, ptr)
@name_select_bgt_i32x8 = private constant [17 x i8] c"select_bgt_i32x8\00"
define void @check_select_bgt_i32x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @select_bgt_i32x8(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %cc = icmp sgt i32 %b, %x
  %e = select i1 %cc, i32 %x, i32 %y
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_bgt_i32x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_ule_i32x8(ptr, ptr, ptr, ptr)
@name_select_ule_i32x8 = private constant [17 x i8] c"select_ule_i32x8\00"
define void @check_select_ule_i32x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @select_ule_i32x8(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %cc = icmp ule i32 %b, %x
  %e = select i1 %cc, i32 %x, i32 %y
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_ule_i32x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @add_i32x16(ptr, ptr, ptr, ptr)
@name_add_i32x16 = private constant [11 x i8] c"add_i32x16\00"
define void @check_add_i32x16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @add_i32x16(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = add i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_add_i32x16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @sub_i32x16(ptr, ptr, ptr, ptr)
@name_sub_i32x16 = private constant [11 x i8] c"sub_i32x16\00"
define void @check_sub_i32x16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @sub_i32x16(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = sub i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_sub_i32x16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @rsub_i32x16(ptr, ptr, ptr, ptr)
@name_rsub_i32x16 = private constant [12 x i8] c"rsub_i32x16\00"
define void @check_rsub_i32x16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @rsub_i32x16(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = sub i32 %b, %x
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_rsub_i32x16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @and_i32x16(ptr, ptr, ptr, ptr)
@name_and_i32x16 = private constant [11 x i8] c"and_i32x16\00"
define void @check_and_i32x16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @and_i32x16(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = and i32 %b, %x
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_and_i32x16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @or_i32x16(ptr, ptr, ptr, ptr)
@name_or_i32x16 = private constant [10 x i8] c"or_i32x16\00"
define void @check_or_i32x16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @or_i32x16(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = or i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_or_i32x16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @xor_i32x16(ptr, ptr, ptr, ptr)
@name_xor_i32x16 = private constant [11 x i8] c"xor_i32x16\00"
define void @check_xor_i32x16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @xor_i32x16(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = xor i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_xor_i32x16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @mul_i32x16(ptr, ptr, ptr, ptr)
@name_mul_i32x16 = private constant [11 x i8] c"mul_i32x16\00"
define void @check_mul_i32x16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @mul_i32x16(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = mul i32 %x, %b
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_mul_i32x16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @smin_i32x16(ptr, ptr, ptr, ptr)
@name_smin_i32x16 = private constant [12 x i8] c"smin_i32x16\00"
define void @check_smin_i32x16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @smin_i32x16(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = call i32 @llvm.smin.i32(i32 %x, i32 %b)
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_smin_i32x16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @umax_i32x16(ptr, ptr, ptr, ptr)
@name_umax_i32x16 = private constant [12 x i8] c"umax_i32x16\00"
define void @check_umax_i32x16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @umax_i32x16(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %e = call i32 @llvm.umax.i32(i32 %b, i32 %x)
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_umax_i32x16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_gt_i32x16(ptr, ptr, ptr, ptr)
@name_select_gt_i32x16 = private constant [17 x i8] c"select_gt_i32x16\00"
define void @check_select_gt_i32x16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @select_gt_i32x16(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %cc = icmp sgt i32 %x, %b
  %e = select i1 %cc, i32 %x, i32 %y
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_gt_i32x16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_eq_i32x16(ptr, ptr, ptr, ptr)
@name_select_eq_i32x16 = private constant [17 x i8] c"select_eq_i32x16\00"
define void @check_select_eq_i32x16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @select_eq_i32x16(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %cc = icmp eq i32 %b, %x
  %e = select i1 %cc, i32 %y, i32 %x
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_eq_i32x16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_bgt_i32x16(ptr, ptr, ptr, ptr)
@name_select_bgt_i32x16 = private constant [18 x i8] c"select_bgt_i32x16\00"
define void @check_select_bgt_i32x16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @select_bgt_i32x16(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %cc = icmp sgt i32 %b, %x
  %e = select i1 %cc, i32 %x, i32 %y
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_bgt_i32x16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_ule_i32x16(ptr, ptr, ptr, ptr)
@name_select_ule_i32x16 = private constant [18 x i8] c"select_ule_i32x16\00"
define void @check_select_ule_i32x16(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i32, ptr @bi32, i64 %j
  call void @select_ule_i32x16(ptr %bp, ptr @xi32, ptr @yi32, ptr @out)
  %bbits = load i32, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i32, ptr @xi32, i64 %k
  %xbits = load i32, ptr %xa
  %ya = getelementptr i32, ptr @yi32, i64 %k
  %ybits = load i32, ptr %ya
  %ra = getelementptr i32, ptr @out, i64 %k
  %rbits = load i32, ptr %ra
  %x = add i32 %xbits, 0
  %y = add i32 %ybits, 0
  %b = add i32 %bbits, 0
  %cc = icmp ule i32 %b, %x
  %e = select i1 %cc, i32 %x, i32 %y
  %ok = icmp eq i32 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_ule_i32x16)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 16
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @add_i64x2(ptr, ptr, ptr, ptr)
@name_add_i64x2 = private constant [10 x i8] c"add_i64x2\00"
define void @check_add_i64x2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @add_i64x2(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = add i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_add_i64x2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @sub_i64x2(ptr, ptr, ptr, ptr)
@name_sub_i64x2 = private constant [10 x i8] c"sub_i64x2\00"
define void @check_sub_i64x2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @sub_i64x2(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = sub i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_sub_i64x2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @rsub_i64x2(ptr, ptr, ptr, ptr)
@name_rsub_i64x2 = private constant [11 x i8] c"rsub_i64x2\00"
define void @check_rsub_i64x2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @rsub_i64x2(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = sub i64 %b, %x
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_rsub_i64x2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @and_i64x2(ptr, ptr, ptr, ptr)
@name_and_i64x2 = private constant [10 x i8] c"and_i64x2\00"
define void @check_and_i64x2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @and_i64x2(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = and i64 %b, %x
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_and_i64x2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @or_i64x2(ptr, ptr, ptr, ptr)
@name_or_i64x2 = private constant [9 x i8] c"or_i64x2\00"
define void @check_or_i64x2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @or_i64x2(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = or i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_or_i64x2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @xor_i64x2(ptr, ptr, ptr, ptr)
@name_xor_i64x2 = private constant [10 x i8] c"xor_i64x2\00"
define void @check_xor_i64x2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @xor_i64x2(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = xor i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_xor_i64x2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @mul_i64x2(ptr, ptr, ptr, ptr)
@name_mul_i64x2 = private constant [10 x i8] c"mul_i64x2\00"
define void @check_mul_i64x2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @mul_i64x2(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = mul i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_mul_i64x2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @smin_i64x2(ptr, ptr, ptr, ptr)
@name_smin_i64x2 = private constant [11 x i8] c"smin_i64x2\00"
define void @check_smin_i64x2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @smin_i64x2(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = call i64 @llvm.smin.i64(i64 %x, i64 %b)
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_smin_i64x2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @umax_i64x2(ptr, ptr, ptr, ptr)
@name_umax_i64x2 = private constant [11 x i8] c"umax_i64x2\00"
define void @check_umax_i64x2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @umax_i64x2(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = call i64 @llvm.umax.i64(i64 %b, i64 %x)
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_umax_i64x2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_gt_i64x2(ptr, ptr, ptr, ptr)
@name_select_gt_i64x2 = private constant [16 x i8] c"select_gt_i64x2\00"
define void @check_select_gt_i64x2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @select_gt_i64x2(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %cc = icmp sgt i64 %x, %b
  %e = select i1 %cc, i64 %x, i64 %y
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_gt_i64x2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_eq_i64x2(ptr, ptr, ptr, ptr)
@name_select_eq_i64x2 = private constant [16 x i8] c"select_eq_i64x2\00"
define void @check_select_eq_i64x2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @select_eq_i64x2(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %cc = icmp eq i64 %b, %x
  %e = select i1 %cc, i64 %y, i64 %x
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_eq_i64x2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_bgt_i64x2(ptr, ptr, ptr, ptr)
@name_select_bgt_i64x2 = private constant [17 x i8] c"select_bgt_i64x2\00"
define void @check_select_bgt_i64x2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @select_bgt_i64x2(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %cc = icmp sgt i64 %b, %x
  %e = select i1 %cc, i64 %x, i64 %y
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_bgt_i64x2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_ule_i64x2(ptr, ptr, ptr, ptr)
@name_select_ule_i64x2 = private constant [17 x i8] c"select_ule_i64x2\00"
define void @check_select_ule_i64x2(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @select_ule_i64x2(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %cc = icmp ule i64 %b, %x
  %e = select i1 %cc, i64 %x, i64 %y
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_ule_i64x2)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 2
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @add_i64x4(ptr, ptr, ptr, ptr)
@name_add_i64x4 = private constant [10 x i8] c"add_i64x4\00"
define void @check_add_i64x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @add_i64x4(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = add i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_add_i64x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @sub_i64x4(ptr, ptr, ptr, ptr)
@name_sub_i64x4 = private constant [10 x i8] c"sub_i64x4\00"
define void @check_sub_i64x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @sub_i64x4(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = sub i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_sub_i64x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @rsub_i64x4(ptr, ptr, ptr, ptr)
@name_rsub_i64x4 = private constant [11 x i8] c"rsub_i64x4\00"
define void @check_rsub_i64x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @rsub_i64x4(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = sub i64 %b, %x
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_rsub_i64x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @and_i64x4(ptr, ptr, ptr, ptr)
@name_and_i64x4 = private constant [10 x i8] c"and_i64x4\00"
define void @check_and_i64x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @and_i64x4(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = and i64 %b, %x
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_and_i64x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @or_i64x4(ptr, ptr, ptr, ptr)
@name_or_i64x4 = private constant [9 x i8] c"or_i64x4\00"
define void @check_or_i64x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @or_i64x4(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = or i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_or_i64x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @xor_i64x4(ptr, ptr, ptr, ptr)
@name_xor_i64x4 = private constant [10 x i8] c"xor_i64x4\00"
define void @check_xor_i64x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @xor_i64x4(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = xor i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_xor_i64x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @mul_i64x4(ptr, ptr, ptr, ptr)
@name_mul_i64x4 = private constant [10 x i8] c"mul_i64x4\00"
define void @check_mul_i64x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @mul_i64x4(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = mul i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_mul_i64x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @smin_i64x4(ptr, ptr, ptr, ptr)
@name_smin_i64x4 = private constant [11 x i8] c"smin_i64x4\00"
define void @check_smin_i64x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @smin_i64x4(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = call i64 @llvm.smin.i64(i64 %x, i64 %b)
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_smin_i64x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @umax_i64x4(ptr, ptr, ptr, ptr)
@name_umax_i64x4 = private constant [11 x i8] c"umax_i64x4\00"
define void @check_umax_i64x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @umax_i64x4(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = call i64 @llvm.umax.i64(i64 %b, i64 %x)
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_umax_i64x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_gt_i64x4(ptr, ptr, ptr, ptr)
@name_select_gt_i64x4 = private constant [16 x i8] c"select_gt_i64x4\00"
define void @check_select_gt_i64x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @select_gt_i64x4(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %cc = icmp sgt i64 %x, %b
  %e = select i1 %cc, i64 %x, i64 %y
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_gt_i64x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_eq_i64x4(ptr, ptr, ptr, ptr)
@name_select_eq_i64x4 = private constant [16 x i8] c"select_eq_i64x4\00"
define void @check_select_eq_i64x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @select_eq_i64x4(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %cc = icmp eq i64 %b, %x
  %e = select i1 %cc, i64 %y, i64 %x
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_eq_i64x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_bgt_i64x4(ptr, ptr, ptr, ptr)
@name_select_bgt_i64x4 = private constant [17 x i8] c"select_bgt_i64x4\00"
define void @check_select_bgt_i64x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @select_bgt_i64x4(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %cc = icmp sgt i64 %b, %x
  %e = select i1 %cc, i64 %x, i64 %y
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_bgt_i64x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_ule_i64x4(ptr, ptr, ptr, ptr)
@name_select_ule_i64x4 = private constant [17 x i8] c"select_ule_i64x4\00"
define void @check_select_ule_i64x4(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @select_ule_i64x4(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %cc = icmp ule i64 %b, %x
  %e = select i1 %cc, i64 %x, i64 %y
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_ule_i64x4)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 4
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @add_i64x8(ptr, ptr, ptr, ptr)
@name_add_i64x8 = private constant [10 x i8] c"add_i64x8\00"
define void @check_add_i64x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @add_i64x8(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = add i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_add_i64x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @sub_i64x8(ptr, ptr, ptr, ptr)
@name_sub_i64x8 = private constant [10 x i8] c"sub_i64x8\00"
define void @check_sub_i64x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @sub_i64x8(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = sub i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_sub_i64x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @rsub_i64x8(ptr, ptr, ptr, ptr)
@name_rsub_i64x8 = private constant [11 x i8] c"rsub_i64x8\00"
define void @check_rsub_i64x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @rsub_i64x8(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = sub i64 %b, %x
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_rsub_i64x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @and_i64x8(ptr, ptr, ptr, ptr)
@name_and_i64x8 = private constant [10 x i8] c"and_i64x8\00"
define void @check_and_i64x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @and_i64x8(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = and i64 %b, %x
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_and_i64x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @or_i64x8(ptr, ptr, ptr, ptr)
@name_or_i64x8 = private constant [9 x i8] c"or_i64x8\00"
define void @check_or_i64x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @or_i64x8(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = or i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_or_i64x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @xor_i64x8(ptr, ptr, ptr, ptr)
@name_xor_i64x8 = private constant [10 x i8] c"xor_i64x8\00"
define void @check_xor_i64x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @xor_i64x8(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = xor i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_xor_i64x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @mul_i64x8(ptr, ptr, ptr, ptr)
@name_mul_i64x8 = private constant [10 x i8] c"mul_i64x8\00"
define void @check_mul_i64x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @mul_i64x8(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = mul i64 %x, %b
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_mul_i64x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @smin_i64x8(ptr, ptr, ptr, ptr)
@name_smin_i64x8 = private constant [11 x i8] c"smin_i64x8\00"
define void @check_smin_i64x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @smin_i64x8(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = call i64 @llvm.smin.i64(i64 %x, i64 %b)
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_smin_i64x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @umax_i64x8(ptr, ptr, ptr, ptr)
@name_umax_i64x8 = private constant [11 x i8] c"umax_i64x8\00"
define void @check_umax_i64x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @umax_i64x8(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %e = call i64 @llvm.umax.i64(i64 %b, i64 %x)
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_umax_i64x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_gt_i64x8(ptr, ptr, ptr, ptr)
@name_select_gt_i64x8 = private constant [16 x i8] c"select_gt_i64x8\00"
define void @check_select_gt_i64x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @select_gt_i64x8(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %cc = icmp sgt i64 %x, %b
  %e = select i1 %cc, i64 %x, i64 %y
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_gt_i64x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_eq_i64x8(ptr, ptr, ptr, ptr)
@name_select_eq_i64x8 = private constant [16 x i8] c"select_eq_i64x8\00"
define void @check_select_eq_i64x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @select_eq_i64x8(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %cc = icmp eq i64 %b, %x
  %e = select i1 %cc, i64 %y, i64 %x
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_eq_i64x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_bgt_i64x8(ptr, ptr, ptr, ptr)
@name_select_bgt_i64x8 = private constant [17 x i8] c"select_bgt_i64x8\00"
define void @check_select_bgt_i64x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @select_bgt_i64x8(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %cc = icmp sgt i64 %b, %x
  %e = select i1 %cc, i64 %x, i64 %y
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_bgt_i64x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

declare void @select_ule_i64x8(ptr, ptr, ptr, ptr)
@name_select_ule_i64x8 = private constant [17 x i8] c"select_ule_i64x8\00"
define void @check_select_ule_i64x8(ptr %failures) {
entry:
  br label %outer
outer:
  %j = phi i64 [ 0, %entry ], [ %j1, %outer_next ]
  %bp = getelementptr i64, ptr @bi64, i64 %j
  call void @select_ule_i64x8(ptr %bp, ptr @xi64, ptr @yi64, ptr @out)
  %bbits = load i64, ptr %bp
  br label %inner
inner:
  %k = phi i64 [ 0, %outer ], [ %k1, %inner_next ]
  %xa = getelementptr i64, ptr @xi64, i64 %k
  %xbits = load i64, ptr %xa
  %ya = getelementptr i64, ptr @yi64, i64 %k
  %ybits = load i64, ptr %ya
  %ra = getelementptr i64, ptr @out, i64 %k
  %rbits = load i64, ptr %ra
  %x = add i64 %xbits, 0
  %y = add i64 %ybits, 0
  %b = add i64 %bbits, 0
  %cc = icmp ule i64 %b, %x
  %e = select i1 %cc, i64 %x, i64 %y
  %ok = icmp eq i64 %rbits, %e
  br i1 %ok, label %inner_next, label %fail
fail:
  call void @report(ptr %failures, ptr @name_select_ule_i64x8)
  br label %inner_next
inner_next:
  %k1 = add i64 %k, 1
  %inner_done = icmp eq i64 %k1, 8
  br i1 %inner_done, label %outer_next, label %inner
outer_next:
  %j1 = add i64 %j, 1
  %outer_done = icmp eq i64 %j1, 7
  br i1 %outer_done, label %exit, label %outer
exit:
  ret void
}

define i32 @main() {
  %failures = alloca i32
  store i32 0, ptr %failures
  call void @check_fadd_float4(ptr %failures)
  call void @check_fsub_float4(ptr %failures)
  call void @check_rsub_float4(ptr %failures)
  call void @check_fmul_float4(ptr %failures)
  call void @check_fdiv_float4(ptr %failures)
  call void @check_min_float4(ptr %failures)
  call void @check_max_float4(ptr %failures)
  call void @check_fma_factor_float4(ptr %failures)
  call void @check_fma_first_float4(ptr %failures)
  call void @check_fma_addend_float4(ptr %failures)
  call void @check_fms_float4(ptr %failures)
  call void @check_fadd_float8(ptr %failures)
  call void @check_fsub_float8(ptr %failures)
  call void @check_rsub_float8(ptr %failures)
  call void @check_fmul_float8(ptr %failures)
  call void @check_fdiv_float8(ptr %failures)
  call void @check_min_float8(ptr %failures)
  call void @check_max_float8(ptr %failures)
  call void @check_fma_factor_float8(ptr %failures)
  call void @check_fma_first_float8(ptr %failures)
  call void @check_fma_addend_float8(ptr %failures)
  call void @check_fms_float8(ptr %failures)
  call void @check_fadd_float16(ptr %failures)
  call void @check_fsub_float16(ptr %failures)
  call void @check_rsub_float16(ptr %failures)
  call void @check_fmul_float16(ptr %failures)
  call void @check_fdiv_float16(ptr %failures)
  call void @check_min_float16(ptr %failures)
  call void @check_max_float16(ptr %failures)
  call void @check_fma_factor_float16(ptr %failures)
  call void @check_fma_first_float16(ptr %failures)
  call void @check_fma_addend_float16(ptr %failures)
  call void @check_fms_float16(ptr %failures)
  call void @check_fadd_double2(ptr %failures)
  call void @check_fsub_double2(ptr %failures)
  call void @check_rsub_double2(ptr %failures)
  call void @check_fmul_double2(ptr %failures)
  call void @check_fdiv_double2(ptr %failures)
  call void @check_min_double2(ptr %failures)
  call void @check_max_double2(ptr %failures)
  call void @check_fma_factor_double2(ptr %failures)
  call void @check_fma_first_double2(ptr %failures)
  call void @check_fma_addend_double2(ptr %failures)
  call void @check_fms_double2(ptr %failures)
  call void @check_fadd_double4(ptr %failures)
  call void @check_fsub_double4(ptr %failures)
  call void @check_rsub_double4(ptr %failures)
  call void @check_fmul_double4(ptr %failures)
  call void @check_fdiv_double4(ptr %failures)
  call void @check_min_double4(ptr %failures)
  call void @check_max_double4(ptr %failures)
  call void @check_fma_factor_double4(ptr %failures)
  call void @check_fma_first_double4(ptr %failures)
  call void @check_fma_addend_double4(ptr %failures)
  call void @check_fms_double4(ptr %failures)
  call void @check_fadd_double8(ptr %failures)
  call void @check_fsub_double8(ptr %failures)
  call void @check_rsub_double8(ptr %failures)
  call void @check_fmul_double8(ptr %failures)
  call void @check_fdiv_double8(ptr %failures)
  call void @check_min_double8(ptr %failures)
  call void @check_max_double8(ptr %failures)
  call void @check_fma_factor_double8(ptr %failures)
  call void @check_fma_first_double8(ptr %failures)
  call void @check_fma_addend_double8(ptr %failures)
  call void @check_fms_double8(ptr %failures)
  call void @check_add_i32x4(ptr %failures)
  call void @check_sub_i32x4(ptr %failures)
  call void @check_rsub_i32x4(ptr %failures)
  call void @check_and_i32x4(ptr %failures)
  call void @check_or_i32x4(ptr %failures)
  call void @check_xor_i32x4(ptr %failures)
  call void @check_mul_i32x4(ptr %failures)
  call void @check_smin_i32x4(ptr %failures)
  call void @check_umax_i32x4(ptr %failures)
  call void @check_select_gt_i32x4(ptr %failures)
  call void @check_select_eq_i32x4(ptr %failures)
  call void @check_select_bgt_i32x4(ptr %failures)
  call void @check_select_ule_i32x4(ptr %failures)
  call void @check_add_i32x8(ptr %failures)
  call void @check_sub_i32x8(ptr %failures)
  call void @check_rsub_i32x8(ptr %failures)
  call void @check_and_i32x8(ptr %failures)
  call void @check_or_i32x8(ptr %failures)
  call void @check_xor_i32x8(ptr %failures)
  call void @check_mul_i32x8(ptr %failures)
  call void @check_smin_i32x8(ptr %failures)
  call void @check_umax_i32x8(ptr %failures)
  call void @check_select_gt_i32x8(ptr %failures)
  call void @check_select_eq_i32x8(ptr %failures)
  call void @check_select_bgt_i32x8(ptr %failures)
  call void @check_select_ule_i32x8(ptr %failures)
  call void @check_add_i32x16(ptr %failures)
  call void @check_sub_i32x16(ptr %failures)
  call void @check_rsub_i32x16(ptr %failures)
  call void @check_and_i32x16(ptr %failures)
  call void @check_or_i32x16(ptr %failures)
  call void @check_xor_i32x16(ptr %failures)
  call void @check_mul_i32x16(ptr %failures)
  call void @check_smin_i32x16(ptr %failures)
  call void @check_umax_i32x16(ptr %failures)
  call void @check_select_gt_i32x16(ptr %failures)
  call void @check_select_eq_i32x16(ptr %failures)
  call void @check_select_bgt_i32x16(ptr %failures)
  call void @check_select_ule_i32x16(ptr %failures)
  call void @check_add_i64x2(ptr %failures)
  call void @check_sub_i64x2(ptr %failures)
  call void @check_rsub_i64x2(ptr %failures)
  call void @check_and_i64x2(ptr %failures)
  call void @check_or_i64x2(ptr %failures)
  call void @check_xor_i64x2(ptr %failures)
  call void @check_mul_i64x2(ptr %failures)
  call void @check_smin_i64x2(ptr %failures)
  call void @check_umax_i64x2(ptr %failures)
  call void @check_select_gt_i64x2(ptr %failures)
  call void @check_select_eq_i64x2(ptr %failures)
  call void @check_select_bgt_i64x2(ptr %failures)
  call void @check_select_ule_i64x2(ptr %failures)
  call void @check_add_i64x4(ptr %failures)
  call void @check_sub_i64x4(ptr %failures)
  call void @check_rsub_i64x4(ptr %failures)
  call void @check_and_i64x4(ptr %failures)
  call void @check_or_i64x4(ptr %failures)
  call void @check_xor_i64x4(ptr %failures)
  call void @check_mul_i64x4(ptr %failures)
  call void @check_smin_i64x4(ptr %failures)
  call void @check_umax_i64x4(ptr %failures)
  call void @check_select_gt_i64x4(ptr %failures)
  call void @check_select_eq_i64x4(ptr %failures)
  call void @check_select_bgt_i64x4(ptr %failures)
  call void @check_select_ule_i64x4(ptr %failures)
  call void @check_add_i64x8(ptr %failures)
  call void @check_sub_i64x8(ptr %failures)
  call void @check_rsub_i64x8(ptr %failures)
  call void @check_and_i64x8(ptr %failures)
  call void @check_or_i64x8(ptr %failures)
  call void @check_xor_i64x8(ptr %failures)
  call void @check_mul_i64x8(ptr %failures)
  call void @check_smin_i64x8(ptr %failures)
  call void @check_umax_i64x8(ptr %failures)
  call void @check_select_gt_i64x8(ptr %failures)
  call void @check_select_eq_i64x8(ptr %failures)
  call void @check_select_bgt_i64x8(ptr %failures)
  call void @check_select_ule_i64x8(ptr %failures)
  %r = load i32, ptr %failures
  ret i32 %r
}
