target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of vector_bit_counts.ll and its llc copy (`ref_`) on
; 32 bytes from a sequence whose lanes are sometimes zero or have a single
; bit, and reports each function whose stored counts differ.

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare void @ctlz_v8i8(ptr, ptr)
declare void @ref_ctlz_v8i8(ptr, ptr)
declare void @ctlz_v16i8(ptr, ptr)
declare void @ref_ctlz_v16i8(ptr, ptr)
declare void @ctlz_v4i16(ptr, ptr)
declare void @ref_ctlz_v4i16(ptr, ptr)
declare void @ctlz_v8i16(ptr, ptr)
declare void @ref_ctlz_v8i16(ptr, ptr)
declare void @ctlz_v2i32(ptr, ptr)
declare void @ref_ctlz_v2i32(ptr, ptr)
declare void @ctlz_v4i32(ptr, ptr)
declare void @ref_ctlz_v4i32(ptr, ptr)
declare void @ctlz_v3i32(ptr, ptr)
declare void @ref_ctlz_v3i32(ptr, ptr)
declare void @ctlz_v1i64(ptr, ptr)
declare void @ref_ctlz_v1i64(ptr, ptr)
declare void @ctlz_v2i64(ptr, ptr)
declare void @ref_ctlz_v2i64(ptr, ptr)
declare void @ctlz_v4i64(ptr, ptr)
declare void @ref_ctlz_v4i64(ptr, ptr)
declare void @cttz_v8i8(ptr, ptr)
declare void @ref_cttz_v8i8(ptr, ptr)
declare void @cttz_v16i8(ptr, ptr)
declare void @ref_cttz_v16i8(ptr, ptr)
declare void @cttz_v4i16(ptr, ptr)
declare void @ref_cttz_v4i16(ptr, ptr)
declare void @cttz_v8i16(ptr, ptr)
declare void @ref_cttz_v8i16(ptr, ptr)
declare void @cttz_v2i32(ptr, ptr)
declare void @ref_cttz_v2i32(ptr, ptr)
declare void @cttz_v4i32(ptr, ptr)
declare void @ref_cttz_v4i32(ptr, ptr)
declare void @cttz_v3i32(ptr, ptr)
declare void @ref_cttz_v3i32(ptr, ptr)
declare void @cttz_v1i64(ptr, ptr)
declare void @ref_cttz_v1i64(ptr, ptr)
declare void @cttz_v2i64(ptr, ptr)
declare void @ref_cttz_v2i64(ptr, ptr)
declare void @cttz_v4i64(ptr, ptr)
declare void @ref_cttz_v4i64(ptr, ptr)
@n_ctlz_v8i8 = private constant [10 x i8] c"ctlz_v8i8\00"
@n_ctlz_v16i8 = private constant [11 x i8] c"ctlz_v16i8\00"
@n_ctlz_v4i16 = private constant [11 x i8] c"ctlz_v4i16\00"
@n_ctlz_v8i16 = private constant [11 x i8] c"ctlz_v8i16\00"
@n_ctlz_v2i32 = private constant [11 x i8] c"ctlz_v2i32\00"
@n_ctlz_v4i32 = private constant [11 x i8] c"ctlz_v4i32\00"
@n_ctlz_v3i32 = private constant [11 x i8] c"ctlz_v3i32\00"
@n_ctlz_v1i64 = private constant [11 x i8] c"ctlz_v1i64\00"
@n_ctlz_v2i64 = private constant [11 x i8] c"ctlz_v2i64\00"
@n_ctlz_v4i64 = private constant [11 x i8] c"ctlz_v4i64\00"
@n_cttz_v8i8 = private constant [10 x i8] c"cttz_v8i8\00"
@n_cttz_v16i8 = private constant [11 x i8] c"cttz_v16i8\00"
@n_cttz_v4i16 = private constant [11 x i8] c"cttz_v4i16\00"
@n_cttz_v8i16 = private constant [11 x i8] c"cttz_v8i16\00"
@n_cttz_v2i32 = private constant [11 x i8] c"cttz_v2i32\00"
@n_cttz_v4i32 = private constant [11 x i8] c"cttz_v4i32\00"
@n_cttz_v3i32 = private constant [11 x i8] c"cttz_v3i32\00"
@n_cttz_v1i64 = private constant [11 x i8] c"cttz_v1i64\00"
@n_cttz_v2i64 = private constant [11 x i8] c"cttz_v2i64\00"
@n_cttz_v4i64 = private constant [11 x i8] c"cttz_v4i64\00"

define internal i32 @check(ptr %ours, ptr %theirs, i64 %bytes, ptr %name) {
  %d = call i32 @memcmp(ptr %ours, ptr %theirs, i64 %bytes)
  %same = icmp eq i32 %d, 0
  br i1 %same, label %ok, label %bad
ok:
  ret i32 0
bad:
  %p = call i32 @puts(ptr %name)
  ret i32 1
}

; Fills 32 bytes: words of a linear congruential sequence, shifted right
; by a varying amount, some rounds a single bit or zero per word.
define internal void @fill(ptr %a, i64 %round) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %s = mul i64 %round, 4
  %t = add i64 %s, %i
  %x0 = mul i64 %t, 6364136223846793005
  %x = add i64 %x0, 1442695040888963407
  %sh = lshr i64 %x, 58
  %w0 = lshr i64 %x, %sh
  %kind = urem i64 %t, 7
  %one = shl i64 1, %sh
  %isone = icmp eq i64 %kind, 3
  %w1 = select i1 %isone, i64 %one, i64 %w0
  %iszero = icmp eq i64 %kind, 5
  %w = select i1 %iszero, i64 0, i64 %w1
  %p = getelementptr i64, ptr %a, i64 %i
  store i64 %w, ptr %p, align 8
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, 4
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define i32 @main() {
entry:
  %src = alloca [4 x i64], align 16
  %ours = alloca [4 x i64], align 16
  %theirs = alloca [4 x i64], align 16
  br label %loop
loop:
  %round = phi i64 [ 0, %entry ], [ %round.next, %loop ]
  %fails = phi i32 [ 0, %entry ], [ %f.last, %loop ]
  call void @fill(ptr %src, i64 %round)
  call void @ctlz_v8i8(ptr %src, ptr %ours)
  call void @ref_ctlz_v8i8(ptr %src, ptr %theirs)
  %c0 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_ctlz_v8i8)
  %f0 = add i32 %fails, %c0
  call void @ctlz_v16i8(ptr %src, ptr %ours)
  call void @ref_ctlz_v16i8(ptr %src, ptr %theirs)
  %c1 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_ctlz_v16i8)
  %f1 = add i32 %f0, %c1
  call void @ctlz_v4i16(ptr %src, ptr %ours)
  call void @ref_ctlz_v4i16(ptr %src, ptr %theirs)
  %c2 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_ctlz_v4i16)
  %f2 = add i32 %f1, %c2
  call void @ctlz_v8i16(ptr %src, ptr %ours)
  call void @ref_ctlz_v8i16(ptr %src, ptr %theirs)
  %c3 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_ctlz_v8i16)
  %f3 = add i32 %f2, %c3
  call void @ctlz_v2i32(ptr %src, ptr %ours)
  call void @ref_ctlz_v2i32(ptr %src, ptr %theirs)
  %c4 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_ctlz_v2i32)
  %f4 = add i32 %f3, %c4
  call void @ctlz_v4i32(ptr %src, ptr %ours)
  call void @ref_ctlz_v4i32(ptr %src, ptr %theirs)
  %c5 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_ctlz_v4i32)
  %f5 = add i32 %f4, %c5
  call void @ctlz_v3i32(ptr %src, ptr %ours)
  call void @ref_ctlz_v3i32(ptr %src, ptr %theirs)
  %c6 = call i32 @check(ptr %ours, ptr %theirs, i64 12, ptr @n_ctlz_v3i32)
  %f6 = add i32 %f5, %c6
  call void @ctlz_v1i64(ptr %src, ptr %ours)
  call void @ref_ctlz_v1i64(ptr %src, ptr %theirs)
  %c7 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_ctlz_v1i64)
  %f7 = add i32 %f6, %c7
  call void @ctlz_v2i64(ptr %src, ptr %ours)
  call void @ref_ctlz_v2i64(ptr %src, ptr %theirs)
  %c8 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_ctlz_v2i64)
  %f8 = add i32 %f7, %c8
  call void @ctlz_v4i64(ptr %src, ptr %ours)
  call void @ref_ctlz_v4i64(ptr %src, ptr %theirs)
  %c9 = call i32 @check(ptr %ours, ptr %theirs, i64 32, ptr @n_ctlz_v4i64)
  %f9 = add i32 %f8, %c9
  call void @cttz_v8i8(ptr %src, ptr %ours)
  call void @ref_cttz_v8i8(ptr %src, ptr %theirs)
  %c10 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_cttz_v8i8)
  %f10 = add i32 %f9, %c10
  call void @cttz_v16i8(ptr %src, ptr %ours)
  call void @ref_cttz_v16i8(ptr %src, ptr %theirs)
  %c11 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_cttz_v16i8)
  %f11 = add i32 %f10, %c11
  call void @cttz_v4i16(ptr %src, ptr %ours)
  call void @ref_cttz_v4i16(ptr %src, ptr %theirs)
  %c12 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_cttz_v4i16)
  %f12 = add i32 %f11, %c12
  call void @cttz_v8i16(ptr %src, ptr %ours)
  call void @ref_cttz_v8i16(ptr %src, ptr %theirs)
  %c13 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_cttz_v8i16)
  %f13 = add i32 %f12, %c13
  call void @cttz_v2i32(ptr %src, ptr %ours)
  call void @ref_cttz_v2i32(ptr %src, ptr %theirs)
  %c14 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_cttz_v2i32)
  %f14 = add i32 %f13, %c14
  call void @cttz_v4i32(ptr %src, ptr %ours)
  call void @ref_cttz_v4i32(ptr %src, ptr %theirs)
  %c15 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_cttz_v4i32)
  %f15 = add i32 %f14, %c15
  call void @cttz_v3i32(ptr %src, ptr %ours)
  call void @ref_cttz_v3i32(ptr %src, ptr %theirs)
  %c16 = call i32 @check(ptr %ours, ptr %theirs, i64 12, ptr @n_cttz_v3i32)
  %f16 = add i32 %f15, %c16
  call void @cttz_v1i64(ptr %src, ptr %ours)
  call void @ref_cttz_v1i64(ptr %src, ptr %theirs)
  %c17 = call i32 @check(ptr %ours, ptr %theirs, i64 8, ptr @n_cttz_v1i64)
  %f17 = add i32 %f16, %c17
  call void @cttz_v2i64(ptr %src, ptr %ours)
  call void @ref_cttz_v2i64(ptr %src, ptr %theirs)
  %c18 = call i32 @check(ptr %ours, ptr %theirs, i64 16, ptr @n_cttz_v2i64)
  %f18 = add i32 %f17, %c18
  call void @cttz_v4i64(ptr %src, ptr %ours)
  call void @ref_cttz_v4i64(ptr %src, ptr %theirs)
  %c19 = call i32 @check(ptr %ours, ptr %theirs, i64 32, ptr @n_cttz_v4i64)
  %f19 = add i32 %f18, %c19
  %f.last = add i32 %f19, 0
  %round.next = add i64 %round, 1
  %done = icmp eq i64 %round.next, 500
  br i1 %done, label %exit, label %loop
exit:
  %capped = call i32 @llvm.umin.i32(i32 %f.last, i32 100)
  ret i32 %capped
}

declare i32 @llvm.umin.i32(i32, i32)
