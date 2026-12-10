; Checks zmm_openzl.ll against scalar loops on pseudo-random bytes:
; PMADDUBSW adds the products of unsigned bytes of `a` and signed bytes of
; `b` pairwise, saturated to signed words; VPERMB/VPERMD/VPERMPD take the
; lane of the table that the low bits of each index name; VPMULTISHIFTQB
; takes 8 bits of the data qword rotated right by the control byte's low 6
; bits; the truncating stores write the low part (VPMOVSQD clamped signed,
; VPMOVUSDW clamped unsigned) of the lanes whose mask bit is set and keep
; the bytes of the others.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@pmaddubsw_name = private constant [10 x i8] c"pmaddubsw\00"
@pmaddubsw_narrow_name = private constant [17 x i8] c"pmaddubsw_narrow\00"
@permb_name = private constant [6 x i8] c"permb\00"
@permd_name = private constant [6 x i8] c"permd\00"
@permpd_name = private constant [7 x i8] c"permpd\00"
@multishift_name = private constant [11 x i8] c"multishift\00"
@pmovdb_name = private constant [7 x i8] c"pmovdb\00"
@pmovwb_name = private constant [7 x i8] c"pmovwb\00"
@pmovsqd_name = private constant [8 x i8] c"pmovsqd\00"
@pmovusdw_name = private constant [9 x i8] c"pmovusdw\00"
@dword_lanes_name = private constant [12 x i8] c"dword_lanes\00"
@masked_bytes_name = private constant [13 x i8] c"masked_bytes\00"

declare void @pmaddubsw(ptr, ptr, ptr)
declare void @pmaddubsw_narrow(ptr, ptr, ptr, ptr)
declare void @permb(ptr, ptr, ptr)
declare void @permd(ptr, ptr, ptr)
declare void @permpd(ptr, ptr, ptr)
declare void @multishift(ptr, ptr, ptr)
declare void @pmovdb(ptr, ptr, i16)
declare void @pmovwb(ptr, ptr, i32)
declare void @pmovsqd(ptr, ptr, i8)
declare void @pmovusdw(ptr, ptr)
declare void @dword_lanes(ptr, ptr, ptr)
declare void @masked_bytes(ptr, ptr, i16)
declare i32 @memcmp(ptr, ptr, i64)
declare i32 @puts(ptr)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)
declare i64 @llvm.fshr.i64(i64, i64, i64)
declare i32 @llvm.smax.i32(i32, i32)
declare i32 @llvm.smin.i32(i32, i32)
declare i64 @llvm.smax.i64(i64, i64)
declare i64 @llvm.smin.i64(i64, i64)
declare i32 @llvm.umin.i32(i32, i32)

define i32 @check(ptr %actual, ptr %expected, i64 %size, ptr %name) {
  %difference = call i32 @memcmp(ptr %actual, ptr %expected, i64 %size)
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

; Each word of `%out`: zext(a[2w]) * sext(b[2w]) + zext(a[2w+1]) *
; sext(b[2w+1]), clamped to [-32768, 32767].
define void @pmaddubsw_reference(ptr %out, ptr %a, ptr %b) {
entry:
  br label %loop
loop:
  %w = phi i64 [ 0, %entry ], [ %next, %loop ]
  %even = shl i64 %w, 1
  %odd = or i64 %even, 1
  %a0p = getelementptr i8, ptr %a, i64 %even
  %a1p = getelementptr i8, ptr %a, i64 %odd
  %b0p = getelementptr i8, ptr %b, i64 %even
  %b1p = getelementptr i8, ptr %b, i64 %odd
  %a0 = load i8, ptr %a0p
  %a1 = load i8, ptr %a1p
  %b0 = load i8, ptr %b0p
  %b1 = load i8, ptr %b1p
  %a0x = zext i8 %a0 to i32
  %a1x = zext i8 %a1 to i32
  %b0x = sext i8 %b0 to i32
  %b1x = sext i8 %b1 to i32
  %p0 = mul i32 %a0x, %b0x
  %p1 = mul i32 %a1x, %b1x
  %sum = add i32 %p0, %p1
  %low = call i32 @llvm.smax.i32(i32 %sum, i32 -32768)
  %clamped = call i32 @llvm.smin.i32(i32 %low, i32 32767)
  %word = trunc i32 %clamped to i16
  %slot = getelementptr i16, ptr %out, i64 %w
  store i16 %word, ptr %slot
  %next = add i64 %w, 1
  %done = icmp eq i64 %next, 32
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; Each byte times the byte of `%c`.
define void @multiply_bytes(ptr %out, ptr %c) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %xp = getelementptr i8, ptr %out, i64 %i
  %cp = getelementptr i8, ptr %c, i64 %i
  %x = load i8, ptr %xp
  %y = load i8, ptr %cp
  %product = mul i8 %x, %y
  store i8 %product, ptr %xp
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @permb_reference(ptr %out, ptr %table, ptr %indices) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %ip = getelementptr i8, ptr %indices, i64 %i
  %index = load i8, ptr %ip
  %low = and i8 %index, 63
  %lane = zext i8 %low to i64
  %tp = getelementptr i8, ptr %table, i64 %lane
  %value = load i8, ptr %tp
  %op = getelementptr i8, ptr %out, i64 %i
  store i8 %value, ptr %op
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @permd_reference(ptr %out, ptr %table, ptr %indices) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %ip = getelementptr i32, ptr %indices, i64 %i
  %index = load i32, ptr %ip
  %low = and i32 %index, 15
  %lane = zext i32 %low to i64
  %tp = getelementptr i32, ptr %table, i64 %lane
  %value = load i32, ptr %tp
  %op = getelementptr i32, ptr %out, i64 %i
  store i32 %value, ptr %op
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 16
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; On the bits of the doubles, which arbitrary bytes may make NaNs of.
define void @permpd_reference(ptr %out, ptr %table, ptr %indices) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %ip = getelementptr i64, ptr %indices, i64 %i
  %index = load i64, ptr %ip
  %lane = and i64 %index, 7
  %tp = getelementptr i64, ptr %table, i64 %lane
  %value = load i64, ptr %tp
  %op = getelementptr i64, ptr %out, i64 %i
  store i64 %value, ptr %op
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 8
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @multishift_reference(ptr %out, ptr %control, ptr %data) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %qword = lshr i64 %i, 3
  %dp = getelementptr i64, ptr %data, i64 %qword
  %d = load i64, ptr %dp
  %cp = getelementptr i8, ptr %control, i64 %i
  %c = load i8, ptr %cp
  %cx = zext i8 %c to i64
  %shift = and i64 %cx, 63
  %rotated = call i64 @llvm.fshr.i64(i64 %d, i64 %d, i64 %shift)
  %byte = trunc i64 %rotated to i8
  %op = getelementptr i8, ptr %out, i64 %i
  store i8 %byte, ptr %op
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; Kind 0 truncates, 1 clamps signed, 2 clamps unsigned; lanes of `%wide`
; bytes stored as `%narrow` bytes where bit `i` of `%mask` is set.
define void @truncate_reference(ptr %out, ptr %a, i64 %mask, i64 %wide, i64 %narrow, i32 %kind) {
entry:
  %lanes = udiv i64 64, %wide
  %bits = mul i64 %narrow, 8
  %max_unsigned = shl i64 1, %bits
  %unsigned_top = sub i64 %max_unsigned, 1
  %half_bits = sub i64 %bits, 1
  %max_signed_bound = shl i64 1, %half_bits
  %signed_top = sub i64 %max_signed_bound, 1
  %signed_bottom = sub i64 0, %max_signed_bound
  %wide_bits = mul i64 %wide, 8
  %unused = sub i64 64, %wide_bits
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %latch ]
  %bit = lshr i64 %mask, %i
  %active = trunc i64 %bit to i1
  br i1 %active, label %store, label %latch
store:
  %offset = mul i64 %i, %wide
  %ap = getelementptr i8, ptr %a, i64 %offset
  br label %gather
gather:
  ; The lane's `%wide` bytes, the first in the lowest.
  %k = phi i64 [ 0, %store ], [ %kn, %gather ]
  %partial = phi i64 [ 0, %store ], [ %raw, %gather ]
  %kp = getelementptr i8, ptr %ap, i64 %k
  %kb = load i8, ptr %kp
  %kx = zext i8 %kb to i64
  %kbits = mul i64 %k, 8
  %placed = shl i64 %kx, %kbits
  %raw = or i64 %partial, %placed
  %kn = add i64 %k, 1
  %kdone = icmp eq i64 %kn, %wide
  br i1 %kdone, label %extend, label %gather
extend:
  ; Sign- or zero-extended from `%wide` bytes.
  %up = shl i64 %raw, %unused
  %signed = ashr i64 %up, %unused
  %unsigned = lshr i64 %up, %unused
  %is_signed = icmp eq i32 %kind, 1
  %is_unsigned = icmp eq i32 %kind, 2
  %smax = call i64 @llvm.smax.i64(i64 %signed, i64 %signed_bottom)
  %sclamped = call i64 @llvm.smin.i64(i64 %smax, i64 %signed_top)
  %ubig = icmp ugt i64 %unsigned, %unsigned_top
  %uclamped = select i1 %ubig, i64 %unsigned_top, i64 %unsigned
  %pick = select i1 %is_signed, i64 %sclamped, i64 %raw
  %value = select i1 %is_unsigned, i64 %uclamped, i64 %pick
  %slot = mul i64 %i, %narrow
  %op = getelementptr i8, ptr %out, i64 %slot
  br label %bytes
bytes:
  %j = phi i64 [ 0, %extend ], [ %jn, %bytes ]
  %jbits = mul i64 %j, 8
  %shifted = lshr i64 %value, %jbits
  %b = trunc i64 %shifted to i8
  %bp = getelementptr i8, ptr %op, i64 %j
  store i8 %b, ptr %bp
  %jn = add i64 %j, 1
  %jdone = icmp eq i64 %jn, %narrow
  br i1 %jdone, label %latch, label %bytes
latch:
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %lanes
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; Indices limited to the defined lanes, the first four of each 16.
define void @lane_indices(ptr %indices) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %ip = getelementptr i8, ptr %indices, i64 %i
  %index = load i8, ptr %ip
  %limited = and i8 %index, 51
  store i8 %limited, ptr %ip
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @dword_lanes_reference(ptr %out, ptr %p, ptr %indices) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %ip = getelementptr i8, ptr %indices, i64 %i
  %index = load i8, ptr %ip
  %low = and i8 %index, 3
  %lane = zext i8 %low to i64
  %pp = getelementptr i8, ptr %p, i64 %lane
  %value = load i8, ptr %pp
  %op = getelementptr i8, ptr %out, i64 %i
  store i8 %value, ptr %op
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @masked_bytes_reference(ptr %out, ptr %p, i16 %mask) {
entry:
  %m = zext i16 %mask to i64
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %bit = lshr i64 %m, %i
  %active = trunc i64 %bit to i1
  %pp = getelementptr i8, ptr %p, i64 %i
  %loaded = load i8, ptr %pp
  %value = select i1 %active, i8 %loaded, i8 0
  %op = getelementptr i8, ptr %out, i64 %i
  store i8 %value, ptr %op
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 16
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; One round of every check on inputs from `%seed`.
define i32 @round(i64 %seed) {
entry:
  %a = alloca [64 x i8], align 64
  %b = alloca [64 x i8], align 64
  %c = alloca [64 x i8], align 64
  %actual = alloca [64 x i8], align 64
  %expected = alloca [64 x i8], align 64
  %s1 = add i64 %seed, 1
  %s2 = add i64 %seed, 2
  call void @fill(ptr %a, i64 %seed)
  call void @fill(ptr %b, i64 %s1)
  call void @fill(ptr %c, i64 %s2)
  %mask64 = mul i64 %seed, 11400714819323198485

  call void @pmaddubsw(ptr %actual, ptr %a, ptr %b)
  call void @pmaddubsw_reference(ptr %expected, ptr %a, ptr %b)
  %f0 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @pmaddubsw_name)

  call void @pmaddubsw_narrow(ptr %actual, ptr %a, ptr %b, ptr %c)
  call void @multiply_bytes(ptr %expected, ptr %c)
  %f1 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @pmaddubsw_narrow_name)

  call void @permb(ptr %actual, ptr %a, ptr %b)
  call void @permb_reference(ptr %expected, ptr %a, ptr %b)
  %f2 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @permb_name)

  call void @permd(ptr %actual, ptr %a, ptr %b)
  call void @permd_reference(ptr %expected, ptr %a, ptr %b)
  %f3 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @permd_name)

  call void @permpd(ptr %actual, ptr %a, ptr %b)
  call void @permpd_reference(ptr %expected, ptr %a, ptr %b)
  %f4 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @permpd_name)

  call void @multishift(ptr %actual, ptr %a, ptr %b)
  call void @multishift_reference(ptr %expected, ptr %a, ptr %b)
  %f5 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @multishift_name)

  call void @llvm.memset.p0.i64(ptr %actual, i8 90, i64 64, i1 false)
  call void @llvm.memset.p0.i64(ptr %expected, i8 90, i64 64, i1 false)
  %mask16 = trunc i64 %mask64 to i16
  %mask16x = zext i16 %mask16 to i64
  call void @pmovdb(ptr %actual, ptr %a, i16 %mask16)
  call void @truncate_reference(ptr %expected, ptr %a, i64 %mask16x, i64 4, i64 1, i32 0)
  %f6 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @pmovdb_name)

  %mask32 = trunc i64 %mask64 to i32
  %mask32x = zext i32 %mask32 to i64
  call void @pmovwb(ptr %actual, ptr %a, i32 %mask32)
  call void @truncate_reference(ptr %expected, ptr %a, i64 %mask32x, i64 2, i64 1, i32 0)
  %f7 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @pmovwb_name)

  %mask8 = trunc i64 %mask64 to i8
  %mask8x = zext i8 %mask8 to i64
  call void @pmovsqd(ptr %actual, ptr %a, i8 %mask8)
  call void @truncate_reference(ptr %expected, ptr %a, i64 %mask8x, i64 8, i64 4, i32 1)
  %f8 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @pmovsqd_name)

  call void @pmovusdw(ptr %actual, ptr %a)
  call void @truncate_reference(ptr %expected, ptr %a, i64 65535, i64 4, i64 2, i32 2)
  %f9 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @pmovusdw_name)

  call void @lane_indices(ptr %b)
  call void @dword_lanes(ptr %actual, ptr %a, ptr %b)
  call void @dword_lanes_reference(ptr %expected, ptr %a, ptr %b)
  %f10 = call i32 @check(ptr %actual, ptr %expected, i64 64, ptr @dword_lanes_name)

  call void @masked_bytes(ptr %actual, ptr %a, i16 %mask16)
  call void @masked_bytes_reference(ptr %expected, ptr %a, i16 %mask16)
  %f11 = call i32 @check(ptr %actual, ptr %expected, i64 16, ptr @masked_bytes_name)

  %t0 = add i32 %f0, %f1
  %t1 = add i32 %t0, %f2
  %t2 = add i32 %t1, %f3
  %t3 = add i32 %t2, %f4
  %t4 = add i32 %t3, %f5
  %t5 = add i32 %t4, %f6
  %t6 = add i32 %t5, %f7
  %t7 = add i32 %t6, %f8
  %t8 = add i32 %t7, %f9
  %t9 = add i32 %t8, %f10
  %t10 = add i32 %t9, %f11
  ret i32 %t10
}

define i32 @main() {
entry:
  br label %loop
loop:
  %seed = phi i64 [ 1, %entry ], [ %next, %loop ]
  %failures = phi i32 [ 0, %entry ], [ %total, %loop ]
  %f = call i32 @round(i64 %seed)
  %total = add i32 %failures, %f
  %next = add i64 %seed, 1
  %done = icmp eq i64 %next, 200
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %total
}
