; Checks compress_expand.ll against scalar loops: compress packs the active
; elements towards element 0 and keeps the pass-through's after them;
; expand gives the active elements the source's, one after another, and the
; others the pass-through's. Masks: none, all, alternating and pseudorandom.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@compress_b_name = private constant [11 x i8] c"compress_b\00"
@compress_b_zero_name = private constant [16 x i8] c"compress_b_zero\00"
@compress_b_below_name = private constant [17 x i8] c"compress_b_below\00"
@compress_b_none_name = private constant [16 x i8] c"compress_b_none\00"
@expand_b_name = private constant [9 x i8] c"expand_b\00"
@expandload_b_name = private constant [13 x i8] c"expandload_b\00"
@compressstore_b_name = private constant [16 x i8] c"compressstore_b\00"
@expand_w_name = private constant [9 x i8] c"expand_w\00"
@expandload_q_name = private constant [13 x i8] c"expandload_q\00"
@compressstore_ps_name = private constant [17 x i8] c"compressstore_ps\00"
@masked_load_b_name = private constant [14 x i8] c"masked_load_b\00"
@zeros = private constant [64 x i8] zeroinitializer

declare void @compress_b(ptr, ptr, ptr, i64)
declare void @compress_b_zero(ptr, ptr, i64)
declare void @compress_b_below(ptr, ptr, ptr)
declare void @compress_b_none(ptr, ptr, ptr)
declare void @expand_b(ptr, ptr, ptr, i64)
declare void @expandload_b(ptr, ptr, i64)
declare void @compressstore_b(ptr, ptr, i64)
declare void @expand_w(ptr, ptr, ptr, i16)
declare void @expandload_q(ptr, ptr, i8)
declare void @compressstore_ps(ptr, ptr, i16)
declare void @masked_load_b(ptr, ptr, i64)
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)

define i32 @check(ptr %actual, ptr %expected, i64 %bytes, ptr %name) {
  %difference = call i32 @memcmp(ptr %actual, ptr %expected, i64 %bytes)
  %ok = icmp eq i32 %difference, 0
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

; Copies element `from` of `source` to element `to` of `out`, `size` bytes.
define void @copy_element(ptr %out, i64 %to, ptr %source, i64 %from, i64 %size) {
  %d = mul i64 %to, %size
  %s = mul i64 %from, %size
  %dst = getelementptr i8, ptr %out, i64 %d
  %src = getelementptr i8, ptr %source, i64 %s
  call void @llvm.memcpy.p0.p0.i64(ptr %dst, ptr %src, i64 %size, i1 false)
  ret void
}

; `out` = the pass-through, then the active elements of `data` from 0 on.
define void @reference_compress(ptr %out, ptr %data, ptr %pass, i64 %mask, i64 %count, i64 %size) {
entry:
  %bytes = mul i64 %count, %size
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr %pass, i64 %bytes, i1 false)
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %latch ]
  %j = phi i64 [ 0, %entry ], [ %j.next, %latch ]
  %bit = lshr i64 %mask, %i
  %low = and i64 %bit, 1
  %active = icmp ne i64 %low, 0
  br i1 %active, label %take, label %latch
take:
  call void @copy_element(ptr %out, i64 %j, ptr %data, i64 %i, i64 %size)
  br label %latch
latch:
  %j.next = add i64 %j, %low
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %count
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; Element i of `out` = the next element of `data` where active, the
; pass-through's elsewhere.
define void @reference_expand(ptr %out, ptr %data, ptr %pass, i64 %mask, i64 %count, i64 %size) {
entry:
  %bytes = mul i64 %count, %size
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr %pass, i64 %bytes, i1 false)
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %latch ]
  %j = phi i64 [ 0, %entry ], [ %j.next, %latch ]
  %bit = lshr i64 %mask, %i
  %low = and i64 %bit, 1
  %active = icmp ne i64 %low, 0
  br i1 %active, label %take, label %latch
take:
  call void @copy_element(ptr %out, i64 %i, ptr %data, i64 %j, i64 %size)
  br label %latch
latch:
  %j.next = add i64 %j, %low
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %count
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; Element i of `out` = `data`'s where active, zero elsewhere.
define void @reference_masked(ptr %out, ptr %data, i64 %mask) {
entry:
  call void @llvm.memcpy.p0.p0.i64(ptr %out, ptr @zeros, i64 64, i1 false)
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %latch ]
  %bit = lshr i64 %mask, %i
  %low = and i64 %bit, 1
  %active = icmp ne i64 %low, 0
  br i1 %active, label %take, label %latch
take:
  call void @copy_element(ptr %out, i64 %i, ptr %data, i64 %i, i64 1)
  br label %latch
latch:
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; Bytes 1, 2, ... of a linear congruential sequence from `seed`.
define void @fill(ptr %out, i64 %seed) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %state = phi i64 [ %seed, %entry ], [ %advanced, %loop ]
  %scaled = mul i64 %state, 6364136223846793005
  %advanced = add i64 %scaled, 1442695040888963407
  %high = lshr i64 %advanced, 56
  %byte = trunc i64 %high to i8
  %slot = getelementptr i8, ptr %out, i64 %i
  store i8 %byte, ptr %slot, align 1
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; The failures of every function under `mask`.
define i32 @round(i64 %mask, i64 %seed) {
  %a = alloca [64 x i8], align 64
  %pass = alloca [64 x i8], align 64
  %actual = alloca [64 x i8], align 64
  %expected = alloca [64 x i8], align 64
  call void @fill(ptr %a, i64 %seed)
  %seed2 = add i64 %seed, 77
  call void @fill(ptr %pass, i64 %seed2)
  %m16 = trunc i64 %mask to i16
  %m8 = trunc i64 %mask to i8
  %m16w = zext i16 %m16 to i64
  %m8w = zext i8 %m8 to i64

  call void @compress_b(ptr %actual, ptr %a, ptr %pass, i64 %mask)
  call void @reference_compress(ptr %expected, ptr %a, ptr %pass, i64 %mask, i64 64, i64 1)
  %f1 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @compress_b_name)

  call void @compress_b_zero(ptr %actual, ptr %a, i64 %mask)
  call void @reference_compress(ptr %expected, ptr %a, ptr @zeros, i64 %mask, i64 64, i64 1)
  %f2 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @compress_b_zero_name)

  call void @expand_b(ptr %actual, ptr %a, ptr %pass, i64 %mask)
  call void @reference_expand(ptr %expected, ptr %a, ptr %pass, i64 %mask, i64 64, i64 1)
  %f3 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @expand_b_name)

  call void @expandload_b(ptr %actual, ptr %a, i64 %mask)
  call void @reference_expand(ptr %expected, ptr %a, ptr @zeros, i64 %mask, i64 64, i64 1)
  %f4 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @expandload_b_name)

  ; The memory after the stored elements keeps its bytes.
  call void @llvm.memcpy.p0.p0.i64(ptr %actual, ptr %pass, i64 64, i1 false)
  call void @compressstore_b(ptr %actual, ptr %a, i64 %mask)
  call void @reference_compress(ptr %expected, ptr %a, ptr %pass, i64 %mask, i64 64, i64 1)
  %f5 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @compressstore_b_name)

  call void @expand_w(ptr %actual, ptr %a, ptr %pass, i16 %m16)
  call void @reference_expand(ptr %expected, ptr %a, ptr %pass, i64 %m16w, i64 16, i64 2)
  %f6 = call i32 @check(ptr %actual, ptr %expected, i64 32, ptr @expand_w_name)

  call void @expandload_q(ptr %actual, ptr %a, i8 %m8)
  call void @reference_expand(ptr %expected, ptr %a, ptr @zeros, i64 %m8w, i64 8, i64 8)
  %f7 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @expandload_q_name)

  call void @llvm.memcpy.p0.p0.i64(ptr %actual, ptr %pass, i64 64, i1 false)
  call void @compressstore_ps(ptr %actual, ptr %a, i16 %m16)
  call void @reference_compress(ptr %expected, ptr %a, ptr %pass, i64 %m16w, i64 16, i64 4)
  %f8 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @compressstore_ps_name)

  call void @masked_load_b(ptr %actual, ptr %a, i64 %mask)
  call void @reference_masked(ptr %expected, ptr %a, i64 %mask)
  %f9 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @masked_load_b_name)

  %s1 = add i32 %f1, %f2
  %s2 = add i32 %s1, %f3
  %s3 = add i32 %s2, %f4
  %s4 = add i32 %s3, %f5
  %s5 = add i32 %s4, %f6
  %s6 = add i32 %s5, %f7
  %s7 = add i32 %s6, %f8
  %s8 = add i32 %s7, %f9
  ret i32 %s8
}

; The mask of the compare `a < pass`, unsigned, lane 0 lowest.
define i64 @below_mask(ptr %a, ptr %pass) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %mask = phi i64 [ 0, %entry ], [ %mask.next, %loop ]
  %pa = getelementptr i8, ptr %a, i64 %i
  %pb = getelementptr i8, ptr %pass, i64 %i
  %x = load i8, ptr %pa, align 1
  %y = load i8, ptr %pb, align 1
  %below = icmp ult i8 %x, %y
  %bit = zext i1 %below to i64
  %placed = shl i64 %bit, %i
  %mask.next = or i64 %mask, %placed
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %mask.next
}

define i32 @compares(i64 %seed) {
  %a = alloca [64 x i8], align 64
  %pass = alloca [64 x i8], align 64
  %actual = alloca [64 x i8], align 64
  %expected = alloca [64 x i8], align 64
  call void @fill(ptr %a, i64 %seed)
  %seed2 = add i64 %seed, 5
  call void @fill(ptr %pass, i64 %seed2)
  %mask = call i64 @below_mask(ptr %a, ptr %pass)
  call void @compress_b_below(ptr %actual, ptr %a, ptr %pass)
  call void @reference_compress(ptr %expected, ptr %a, ptr %pass, i64 %mask, i64 64, i64 1)
  %f1 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @compress_b_below_name)
  call void @compress_b_none(ptr %actual, ptr %a, ptr %pass)
  %f2 = call i32 @check(ptr %actual, ptr %pass, i64 64, ptr @compress_b_none_name)
  %s = add i32 %f1, %f2
  ret i32 %s
}

define i32 @main() {
  %r0 = call i32 @round(i64 0, i64 1)
  %r1 = call i32 @round(i64 -1, i64 2)
  %r2 = call i32 @round(i64 6148914691236517205, i64 3)
  %r3 = call i32 @round(i64 -8074753904148424243, i64 4)
  %r4 = call i32 @round(i64 81985529216486895, i64 5)
  %c0 = call i32 @compares(i64 6)
  %c1 = call i32 @compares(i64 7)
  %s0 = add i32 %r0, %r1
  %s1 = add i32 %s0, %r2
  %s2 = add i32 %s1, %r3
  %s3 = add i32 %s2, %r4
  %s4 = add i32 %s3, %c0
  %s5 = add i32 %s4, %c1
  ret i32 %s5
}
