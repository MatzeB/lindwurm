; Runs the gathers of gather.ll and prints a fingerprint of each result:
; FNV-1a over its bytes. Indices are negative where the form sign-extends
; them, and the lane `masked` turns off points far outside any object, so
; that loading it would fault.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@table = external global [256 x i32], align 16
@doubles.data = internal global [256 x double] zeroinitializer, align 16
@floats.data = internal global [256 x float] zeroinitializer, align 16
@dwords.data = internal global [256 x i32] zeroinitializer, align 16
@qwords.data = internal global [256 x i64] zeroinitializer, align 16
@out = internal global [64 x i8] zeroinitializer, align 32
@format = private constant [11 x i8] c"%s %016lx\0A\00"

@column.name = private constant [7 x i8] c"column\00"
@lookup.name = private constant [7 x i8] c"lookup\00"
@strided.name = private constant [8 x i8] c"strided\00"
@floats.name = private constant [7 x i8] c"floats\00"
@doubles.name = private constant [8 x i8] c"doubles\00"
@two_floats.name = private constant [11 x i8] c"two_floats\00"
@two_floats_dword.name = private constant [17 x i8] c"two_floats_dword\00"
@qwords.name = private constant [7 x i8] c"qwords\00"
@masked.name = private constant [7 x i8] c"masked\00"
@pointers.name = private constant [9 x i8] c"pointers\00"
@expanded.name = private constant [9 x i8] c"expanded\00"
@variable_mask.name = private constant [14 x i8] c"variable_mask\00"
@lookup_where.name = private constant [13 x i8] c"lookup_where\00"
@floats_where.name = private constant [13 x i8] c"floats_where\00"
@two_floats_where.name = private constant [17 x i8] c"two_floats_where\00"
@strided_where.name = private constant [14 x i8] c"strided_where\00"

@lookup.indices = private constant [8 x i32] [i32 0, i32 255, i32 7, i32 128, i32 3, i32 3, i32 200, i32 64]
@strided.indices = private constant [8 x i64] [i64 0, i64 9, i64 -4, i64 30, i64 -100, i64 77, i64 1, i64 -1]
@floats.indices = private constant [8 x i32] [i32 -128, i32 127, i32 0, i32 -1, i32 5, i32 -77, i32 64, i32 1]
@doubles.indices = private constant [4 x i32] [i32 -3, i32 100, i32 -128, i32 9]
@two.indices = private constant [2 x i64] [i64 -60, i64 33]
@two.dword.indices = private constant [2 x i32] [i32 17, i32 -2]
@qwords.indices = private constant [4 x i64] [i64 5, i64 -5, i64 120, i64 -127]
@qwords.narrow = private constant [2 x i32] [i32 -64, i32 63]
; Variable masks: every lane they turn off has an index far outside any
; object.
@variable.indices = private constant [4 x i32] [i32 9, i32 -2147483648, i32 0, i32 -5]
@where.keys = private constant [8 x i32] [i32 3, i32 -1, i32 17, i32 -1, i32 0, i32 99, i32 -1, i32 4]
@where.indices = private constant [8 x i32] [i32 1, i32 2147483647, i32 200, i32 -2147483648, i32 255, i32 7, i32 2147483647, i32 2147483647]
@limits = private constant [8 x float] [float 0.0, float 1.0e9, float -1.0e9, float 5.0, float 3.0e9, float -3.0e9, float 0.0, float 1.0]
@two.where.indices = private constant [2 x i32] [i32 5, i32 2000000000]
@strided.keys = private constant [8 x i32] [i32 101, i32 5, i32 200, i32 100, i32 1000, i32 0, i32 4000000000, i32 77]
@strided.where.indices = private constant [8 x i64] [i64 3, i64 4611686018427387904, i64 -90, i64 -4611686018427387904, i64 12, i64 1152921504606846976, i64 -1, i64 2305843009213693952]
; Lane 1 is off: its index points 8 GiB past the base.
@masked.indices = private constant [4 x i32] [i32 4, i32 2147483647, i32 -9, i32 0]

declare void @column(ptr, i64, i64, ptr)
declare void @lookup(ptr, ptr)
declare void @strided(ptr, ptr, ptr)
declare void @floats(ptr, ptr, ptr)
declare void @doubles(ptr, ptr, ptr)
declare void @two_floats(ptr, ptr, ptr)
declare void @two_floats_dword(ptr, ptr, ptr)
declare void @qwords(ptr, ptr, ptr, ptr)
declare void @masked(ptr, ptr, ptr)
declare void @pointers(ptr, ptr)
declare void @expanded(ptr, ptr, ptr)
declare void @variable_mask(ptr, ptr, ptr)
declare void @lookup_where(ptr, ptr, ptr)
declare void @floats_where(ptr, ptr, ptr, ptr)
declare void @two_floats_where(ptr, ptr, ptr)
declare void @strided_where(ptr, ptr, ptr, ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare i32 @printf(ptr, ...)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)

; Fills the arrays with values that differ in every lane.
define internal void @fill() {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %i32 = trunc i64 %i to i32
  %mixed = mul i32 %i32, 2654435761
  %d = sitofp i32 %mixed to double
  %dp = getelementptr [256 x double], ptr @doubles.data, i64 0, i64 %i
  store double %d, ptr %dp, align 8
  %f = sitofp i32 %mixed to float
  %fp = getelementptr [256 x float], ptr @floats.data, i64 0, i64 %i
  store float %f, ptr %fp, align 4
  %wp = getelementptr [256 x i32], ptr @dwords.data, i64 0, i64 %i
  store i32 %mixed, ptr %wp, align 4
  %t = xor i32 %mixed, 1515870810
  %tp = getelementptr [256 x i32], ptr @table, i64 0, i64 %i
  store i32 %t, ptr %tp, align 4
  %wide = sext i32 %mixed to i64
  %q = mul i64 %wide, 6364136223846793005
  %qp = getelementptr [256 x i64], ptr @qwords.data, i64 0, i64 %i
  store i64 %q, ptr %qp, align 8
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 256
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

; Prints `name` and the FNV-1a hash of the first `size` bytes of @out, then
; clears them.
define internal void @report(ptr %name, i64 %size) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %hash = phi i64 [ -3750763034362895579, %entry ], [ %mixed, %loop ]
  %p = getelementptr i8, ptr @out, i64 %i
  %byte = load i8, ptr %p, align 1
  %wide = zext i8 %byte to i64
  %x = xor i64 %hash, %wide
  %mixed = mul i64 %x, 1099511628211
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %size
  br i1 %done, label %exit, label %loop

exit:
  %r = call i32 (ptr, ...) @printf(ptr @format, ptr %name, i64 %mixed)
  call void @llvm.memset.p0.i64(ptr @out, i8 0, i64 64, i1 false)
  ret void
}

define i32 @main() {
  call void @fill()
  call void @column(ptr @doubles.data, i64 3, i64 5, ptr @out)
  call void @report(ptr @column.name, i64 32)
  call void @lookup(ptr @lookup.indices, ptr @out)
  call void @report(ptr @lookup.name, i64 32)
  %dwords.middle = getelementptr i8, ptr @dwords.data, i64 512
  call void @strided(ptr %dwords.middle, ptr @strided.indices, ptr @out)
  call void @report(ptr @strided.name, i64 32)
  %floats.middle = getelementptr i8, ptr @floats.data, i64 512
  call void @floats(ptr %floats.middle, ptr @floats.indices, ptr @out)
  call void @report(ptr @floats.name, i64 32)
  %doubles.middle = getelementptr i8, ptr @doubles.data, i64 1024
  call void @doubles(ptr %doubles.middle, ptr @doubles.indices, ptr @out)
  call void @report(ptr @doubles.name, i64 32)
  call void @two_floats(ptr %floats.middle, ptr @two.indices, ptr @out)
  call void @report(ptr @two_floats.name, i64 8)
  call void @two_floats_dword(ptr %floats.middle, ptr @two.dword.indices, ptr @out)
  call void @report(ptr @two_floats_dword.name, i64 8)
  %qwords.middle = getelementptr i8, ptr @qwords.data, i64 1024
  call void @qwords(ptr %qwords.middle, ptr @qwords.indices, ptr @qwords.narrow, ptr @out)
  call void @report(ptr @qwords.name, i64 48)
  call void @masked(ptr %dwords.middle, ptr @masked.indices, ptr @out)
  call void @report(ptr @masked.name, i64 16)
  %pointers = alloca [4 x ptr], align 16
  %p1 = getelementptr i8, ptr @qwords.data, i64 8
  %p2 = getelementptr i8, ptr @qwords.data, i64 2040
  %p3 = getelementptr i8, ptr @qwords.data, i64 800
  store ptr %qwords.middle, ptr %pointers, align 8
  %s1 = getelementptr ptr, ptr %pointers, i64 1
  store ptr %p1, ptr %s1, align 8
  %s2 = getelementptr ptr, ptr %pointers, i64 2
  store ptr %p2, ptr %s2, align 8
  %s3 = getelementptr ptr, ptr %pointers, i64 3
  store ptr %p3, ptr %s3, align 8
  call void @pointers(ptr %pointers, ptr @out)
  call void @report(ptr @pointers.name, i64 32)
  call void @expanded(ptr %dwords.middle, ptr @floats.indices, ptr @out)
  call void @report(ptr @expanded.name, i64 16)
  call void @variable_mask(ptr %dwords.middle, ptr @variable.indices, ptr @out)
  call void @report(ptr @variable_mask.name, i64 16)
  call void @lookup_where(ptr @where.keys, ptr @where.indices, ptr @out)
  call void @report(ptr @lookup_where.name, i64 28)
  call void @llvm.memcpy.p0.p0.i64(ptr @out, ptr %floats.middle, i64 32, i1 false)
  call void @floats_where(ptr %floats.middle, ptr @floats.indices, ptr @limits, ptr @out)
  call void @report(ptr @floats_where.name, i64 32)
  call void @two_floats_where(ptr %floats.middle, ptr @two.where.indices, ptr @out)
  call void @report(ptr @two_floats_where.name, i64 8)
  call void @strided_where(ptr %dwords.middle, ptr @strided.where.indices, ptr @strided.keys, ptr @out)
  call void @report(ptr @strided_where.name, i64 32)
  ret i32 0
}
