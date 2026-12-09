; Checks zmm_simd.ll against scalar loops: PSHUFB picks byte `b & 15` of
; the 128-bit lane of `a`, or zero where `b` has its sign bit set; PACKUSWB
; saturates the words of `a` and then of `b` to unsigned bytes, 128-bit lane
; by lane. The narrowed forms multiply by ones.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@pshufb_name = private constant [7 x i8] c"pshufb\00"
@pshufb_narrow_name = private constant [14 x i8] c"pshufb_narrow\00"
@packuswb_name = private constant [9 x i8] c"packuswb\00"
@packuswb_narrow_name = private constant [16 x i8] c"packuswb_narrow\00"

declare void @pshufb(ptr, ptr, ptr)
declare void @pshufb_narrow(ptr, ptr, ptr, ptr)
declare void @packuswb(ptr, ptr, ptr)
declare void @packuswb_narrow(ptr, ptr, ptr, ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)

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

define void @reference_pshufb(ptr %out, ptr %a, ptr %b) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %pb = getelementptr i8, ptr %b, i64 %i
  %index = load i8, ptr %pb, align 1
  %low = and i8 %index, 15
  %wide = zext i8 %low to i64
  %lane = and i64 %i, 48
  %at = or i64 %lane, %wide
  %pa = getelementptr i8, ptr %a, i64 %at
  %picked = load i8, ptr %pa, align 1
  %zeroed = icmp slt i8 %index, 0
  %value = select i1 %zeroed, i8 0, i8 %picked
  %po = getelementptr i8, ptr %out, i64 %i
  store i8 %value, ptr %po, align 1
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @reference_packuswb(ptr %out, ptr %a, ptr %b) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  ; Byte i: lane i / 16, from `b` in the upper eight bytes of the lane.
  %lane = lshr i64 %i, 4
  %within = and i64 %i, 15
  %upper = icmp uge i64 %within, 8
  %source = select i1 %upper, ptr %b, ptr %a
  %word_in_lane = and i64 %within, 7
  %lane_words = shl i64 %lane, 3
  %word = or i64 %lane_words, %word_in_lane
  %pw = getelementptr i16, ptr %source, i64 %word
  %w = load i16, ptr %pw, align 1
  %negative = icmp slt i16 %w, 0
  %big = icmp sgt i16 %w, 255
  %low = trunc i16 %w to i8
  %clamped = select i1 %big, i8 -1, i8 %low
  %value = select i1 %negative, i8 0, i8 %clamped
  %po = getelementptr i8, ptr %out, i64 %i
  store i8 %value, ptr %po, align 1
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define i32 @round(i64 %seed) {
  %a = alloca [64 x i8], align 64
  %b = alloca [64 x i8], align 64
  %ones = alloca [64 x i8], align 64
  %actual = alloca [64 x i8], align 64
  %expected = alloca [64 x i8], align 64
  call void @fill(ptr %a, i64 %seed)
  %seed2 = add i64 %seed, 31
  call void @fill(ptr %b, i64 %seed2)
  call void @llvm.memset.p0.i64(ptr %ones, i8 1, i64 64, i1 false)

  call void @reference_pshufb(ptr %expected, ptr %a, ptr %b)
  call void @pshufb(ptr %actual, ptr %a, ptr %b)
  %f1 = call i32 @check(ptr %actual, ptr %expected, ptr @pshufb_name)
  call void @pshufb_narrow(ptr %actual, ptr %a, ptr %b, ptr %ones)
  %f2 = call i32 @check(ptr %actual, ptr %expected, ptr @pshufb_narrow_name)

  call void @reference_packuswb(ptr %expected, ptr %a, ptr %b)
  call void @packuswb(ptr %actual, ptr %a, ptr %b)
  %f3 = call i32 @check(ptr %actual, ptr %expected, ptr @packuswb_name)
  call void @packuswb_narrow(ptr %actual, ptr %a, ptr %b, ptr %ones)
  %f4 = call i32 @check(ptr %actual, ptr %expected, ptr @packuswb_narrow_name)

  %s1 = add i32 %f1, %f2
  %s2 = add i32 %s1, %f3
  %s3 = add i32 %s2, %f4
  ret i32 %s3
}

define i32 @main() {
  %r0 = call i32 @round(i64 1)
  %r1 = call i32 @round(i64 2)
  %r2 = call i32 @round(i64 3)
  %s0 = add i32 %r0, %r1
  %s1 = add i32 %s0, %r2
  ret i32 %s1
}
