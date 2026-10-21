; Checks the zero tests of zero_tests.ll against byte loops. Two 32-byte
; buffers start out zero or both filled alike, then have one bit flipped in
; byte i of the first and byte j of the second (none at 32), for every i
; and j: the vectors are zero or not, equal or not, by each single lane.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@a = internal global [32 x i8] zeroinitializer, align 16
@b = internal global [32 x i8] zeroinitializer, align 16
@failures = internal global i32 0
@avx2 = internal global i1 false

@n.shuffle_zero = private constant [13 x i8] c"shuffle_zero\00"
@n.shuffle_any_ne = private constant [15 x i8] c"shuffle_any_ne\00"
@n.shuffle_zero_v4i32 = private constant [19 x i8] c"shuffle_zero_v4i32\00"
@n.reduce_zero = private constant [12 x i8] c"reduce_zero\00"
@n.reduce_and_zero = private constant [16 x i8] c"reduce_and_zero\00"
@n.bitcast_zero = private constant [13 x i8] c"bitcast_zero\00"
@n.bitcast_equal = private constant [14 x i8] c"bitcast_equal\00"
@n.mask_none_ne_zero = private constant [18 x i8] c"mask_none_ne_zero\00"
@n.mask_all_eq = private constant [12 x i8] c"mask_all_eq\00"
@n.mask_not_all_eq = private constant [16 x i8] c"mask_not_all_eq\00"
@n.reduce_any_ne = private constant [14 x i8] c"reduce_any_ne\00"
@n.reduce_all_eq = private constant [14 x i8] c"reduce_all_eq\00"
@n.mask_any_eq = private constant [12 x i8] c"mask_any_eq\00"
@n.mask_any_ne_v32i8 = private constant [18 x i8] c"mask_any_ne_v32i8\00"
@n.reduce_zero_v4i64 = private constant [18 x i8] c"reduce_zero_v4i64\00"
@n.reduce_zero_v4i64_sse41 = private constant [24 x i8] c"reduce_zero_v4i64_sse41\00"
@n.shuffle_zero_sse2 = private constant [18 x i8] c"shuffle_zero_sse2\00"
@n.mask_all_eq_sse2 = private constant [17 x i8] c"mask_all_eq_sse2\00"
@n.mask_or_any = private constant [12 x i8] c"mask_or_any\00"
@n.bitcast_or_xor_sse2 = private constant [20 x i8] c"bitcast_or_xor_sse2\00"
@n.bitcast_zero_sse2 = private constant [18 x i8] c"bitcast_zero_sse2\00"
@n.mask_select_none = private constant [17 x i8] c"mask_select_none\00"
@n.reduce_or_masks_v4i64 = private constant [22 x i8] c"reduce_or_masks_v4i64\00"

declare i32 @puts(ptr)
declare i32 @shuffle_zero(ptr)
declare i32 @shuffle_any_ne(ptr, ptr)
declare i32 @shuffle_zero_v4i32(ptr)
declare i32 @reduce_zero(ptr)
declare i32 @reduce_and_zero(ptr, ptr)
declare i32 @bitcast_zero(ptr)
declare i32 @bitcast_equal(ptr, ptr)
declare i32 @mask_none_ne_zero(ptr)
declare i32 @mask_all_eq(ptr, ptr)
declare i32 @mask_not_all_eq(ptr, ptr)
declare i32 @reduce_any_ne(ptr, ptr)
declare i32 @reduce_all_eq(ptr, ptr)
declare i32 @mask_any_eq(ptr, ptr)
declare i32 @mask_any_ne_v32i8(ptr, ptr)
declare i32 @reduce_zero_v4i64(ptr)
declare i32 @reduce_zero_v4i64_sse41(ptr)
declare i32 @shuffle_zero_sse2(ptr)
declare i32 @mask_all_eq_sse2(ptr, ptr)
declare i32 @mask_or_any(ptr, ptr)
declare i32 @bitcast_or_xor_sse2(ptr, ptr)
declare i32 @bitcast_zero_sse2(ptr)
declare i32 @mask_select_none(ptr, ptr)
declare i32 @reduce_or_masks_v4i64(ptr, ptr)

define internal void @check(i32 %actual, i32 %expected, ptr %name) {
entry:
  %ok = icmp eq i32 %actual, %expected
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

; 1 if the first %n bytes at %p are zero.
define internal i32 @zero(ptr %p, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %same ]
  %more = icmp ult i64 %i, %n
  br i1 %more, label %body, label %yes
body:
  %pi = getelementptr i8, ptr %p, i64 %i
  %x = load i8, ptr %pi
  %z = icmp eq i8 %x, 0
  %next = add i64 %i, 1
  br i1 %z, label %same, label %no
same:
  br label %loop
yes:
  ret i32 1
no:
  ret i32 0
}

; 1 if the first %n bytes at %p and %q are equal.
define internal i32 @equal(ptr %p, ptr %q, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %same ]
  %more = icmp ult i64 %i, %n
  br i1 %more, label %body, label %yes
body:
  %pi = getelementptr i8, ptr %p, i64 %i
  %qi = getelementptr i8, ptr %q, i64 %i
  %x = load i8, ptr %pi
  %y = load i8, ptr %qi
  %e = icmp eq i8 %x, %y
  %next = add i64 %i, 1
  br i1 %e, label %same, label %no
same:
  br label %loop
yes:
  ret i32 1
no:
  ret i32 0
}

; 1 if a byte of the first 16 has a bit set at both %p and %q.
define internal i32 @overlap(ptr %p, ptr %q) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %none ]
  %more = icmp ult i64 %i, 16
  br i1 %more, label %body, label %no
body:
  %pi = getelementptr i8, ptr %p, i64 %i
  %qi = getelementptr i8, ptr %q, i64 %i
  %x = load i8, ptr %pi
  %y = load i8, ptr %qi
  %m = and i8 %x, %y
  %z = icmp eq i8 %m, 0
  %next = add i64 %i, 1
  br i1 %z, label %none, label %yes
none:
  br label %loop
yes:
  ret i32 1
no:
  ret i32 0
}

; 1 if one of the first four 32-bit lanes is equal at %p and %q.
define internal i32 @lane_equal(ptr %p, ptr %q) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %differs ]
  %more = icmp ult i64 %i, 4
  br i1 %more, label %body, label %no
body:
  %pi = getelementptr i32, ptr %p, i64 %i
  %qi = getelementptr i32, ptr %q, i64 %i
  %x = load i32, ptr %pi
  %y = load i32, ptr %qi
  %e = icmp eq i32 %x, %y
  %next = add i64 %i, 1
  br i1 %e, label %yes, label %differs
differs:
  br label %loop
yes:
  ret i32 1
no:
  ret i32 0
}

; Both buffers zero or filled alike, then bit %i of the first flipped and
; bit %j of the second (byte = bit / 8), none at 256.
define internal void @prepare(i1 %filled, i64 %i, i64 %j) {
entry:
  br label %fill
fill:
  %k = phi i64 [ 0, %entry ], [ %next, %fill ]
  %low = trunc i64 %k to i8
  %pattern = mul i8 %low, 37
  %byte = select i1 %filled, i8 %pattern, i8 0
  %ak = getelementptr i8, ptr @a, i64 %k
  %bk = getelementptr i8, ptr @b, i64 %k
  store i8 %byte, ptr %ak
  store i8 %byte, ptr %bk
  %next = add i64 %k, 1
  %done = icmp eq i64 %next, 32
  br i1 %done, label %flip, label %fill
flip:
  call void @flip(ptr @a, i64 %i)
  call void @flip(ptr @b, i64 %j)
  ret void
}

define internal void @flip(ptr %p, i64 %bit) {
entry:
  %inside = icmp ult i64 %bit, 256
  br i1 %inside, label %flip, label %done
flip:
  %index = lshr i64 %bit, 3
  %shift = and i64 %bit, 7
  %shift8 = trunc i64 %shift to i8
  %mask = shl i8 1, %shift8
  %pk = getelementptr i8, ptr %p, i64 %index
  %old = load i8, ptr %pk
  %new = xor i8 %old, %mask
  store i8 %new, ptr %pk
  br label %done
done:
  ret void
}

define internal void @test_case() {
entry:
  %z16 = call i32 @zero(ptr @a, i64 16)
  %nz16 = xor i32 %z16, 1
  %z32 = call i32 @zero(ptr @a, i64 32)
  %e16 = call i32 @equal(ptr @a, ptr @b, i64 16)
  %ne16 = xor i32 %e16, 1
  %e32 = call i32 @equal(ptr @a, ptr @b, i64 32)
  %ne32 = xor i32 %e32, 1
  %overlap = call i32 @overlap(ptr @a, ptr @b)
  %lane = call i32 @lane_equal(ptr @a, ptr @b)

  %r0 = call i32 @shuffle_zero(ptr @a)
  call void @check(i32 %r0, i32 %z16, ptr @n.shuffle_zero)
  %r1 = call i32 @shuffle_any_ne(ptr @a, ptr @b)
  call void @check(i32 %r1, i32 %ne16, ptr @n.shuffle_any_ne)
  %r2 = call i32 @shuffle_zero_v4i32(ptr @a)
  call void @check(i32 %r2, i32 %nz16, ptr @n.shuffle_zero_v4i32)
  %r3 = call i32 @reduce_zero(ptr @a)
  %z16x2 = shl i32 %nz16, 1
  %seven_or_nine = add i32 %z16x2, 7
  call void @check(i32 %r3, i32 %seven_or_nine, ptr @n.reduce_zero)
  %r4 = call i32 @reduce_and_zero(ptr @a, ptr @b)
  call void @check(i32 %r4, i32 %overlap, ptr @n.reduce_and_zero)
  %r5 = call i32 @bitcast_zero(ptr @a)
  call void @check(i32 %r5, i32 %z16, ptr @n.bitcast_zero)
  %r6 = call i32 @bitcast_equal(ptr @a, ptr @b)
  call void @check(i32 %r6, i32 %e16, ptr @n.bitcast_equal)
  %r7 = call i32 @mask_none_ne_zero(ptr @a)
  call void @check(i32 %r7, i32 %z16, ptr @n.mask_none_ne_zero)
  %r8 = call i32 @mask_all_eq(ptr @a, ptr @b)
  call void @check(i32 %r8, i32 %e16, ptr @n.mask_all_eq)
  %r9 = call i32 @mask_not_all_eq(ptr @a, ptr @b)
  call void @check(i32 %r9, i32 %ne16, ptr @n.mask_not_all_eq)
  %r10 = call i32 @reduce_any_ne(ptr @a, ptr @b)
  call void @check(i32 %r10, i32 %ne16, ptr @n.reduce_any_ne)
  %r11 = call i32 @reduce_all_eq(ptr @a, ptr @b)
  call void @check(i32 %r11, i32 %e16, ptr @n.reduce_all_eq)
  %r12 = call i32 @mask_any_eq(ptr @a, ptr @b)
  call void @check(i32 %r12, i32 %lane, ptr @n.mask_any_eq)
  %r15 = call i32 @reduce_zero_v4i64_sse41(ptr @a)
  call void @check(i32 %r15, i32 %z32, ptr @n.reduce_zero_v4i64_sse41)
  %r16 = call i32 @shuffle_zero_sse2(ptr @a)
  call void @check(i32 %r16, i32 %z16, ptr @n.shuffle_zero_sse2)
  %r17 = call i32 @mask_all_eq_sse2(ptr @a, ptr @b)
  call void @check(i32 %r17, i32 %e16, ptr @n.mask_all_eq_sse2)
  %r18 = call i32 @mask_or_any(ptr @a, ptr @b)
  call void @check(i32 %r18, i32 %ne32, ptr @n.mask_or_any)
  %a8 = getelementptr i8, ptr @a, i64 8
  %b8 = getelementptr i8, ptr @b, i64 8
  %a16 = getelementptr i8, ptr @a, i64 16
  %b16 = getelementptr i8, ptr @b, i64 16
  %a24 = getelementptr i8, ptr @a, i64 24
  %b24 = getelementptr i8, ptr @b, i64 24
  %lo0 = call i32 @equal(ptr @a, ptr @b, i64 8)
  %hi0 = call i32 @equal(ptr %a16, ptr %b16, i64 8)
  %lo1 = call i32 @equal(ptr %a8, ptr %b8, i64 8)
  %hi1 = call i32 @equal(ptr %a24, ptr %b24, i64 8)
  %lane0 = and i32 %lo0, %hi0
  %lane1 = and i32 %lo1, %hi1
  %some = or i32 %lane0, %lane1
  %none = xor i32 %some, 1
  %r19 = call i32 @mask_select_none(ptr @a, ptr @b)
  call void @check(i32 %r19, i32 %none, ptr @n.mask_select_none)
  %r21 = call i32 @bitcast_or_xor_sse2(ptr @a, ptr @b)
  call void @check(i32 %r21, i32 %e32, ptr @n.bitcast_or_xor_sse2)
  %r22 = call i32 @bitcast_zero_sse2(ptr @a)
  call void @check(i32 %r22, i32 %nz16, ptr @n.bitcast_zero_sse2)
  %avx2 = load i1, ptr @avx2
  br i1 %avx2, label %wide, label %done
wide:
  %r13 = call i32 @mask_any_ne_v32i8(ptr @a, ptr @b)
  call void @check(i32 %r13, i32 %ne32, ptr @n.mask_any_ne_v32i8)
  %r14 = call i32 @reduce_zero_v4i64(ptr @a)
  call void @check(i32 %r14, i32 %z32, ptr @n.reduce_zero_v4i64)
  %r20 = call i32 @reduce_or_masks_v4i64(ptr @a, ptr @b)
  call void @check(i32 %r20, i32 %ne32, ptr @n.reduce_or_masks_v4i64)
  br label %done
done:
  ret void
}

; With any argument, the AVX2 functions run too.
define i32 @main(i32 %argc, ptr %argv) {
entry:
  %avx2 = icmp sgt i32 %argc, 1
  store i1 %avx2, ptr @avx2
  br label %filled
filled:
  %f = phi i32 [ 0, %entry ], [ %next_f, %next_filled ]
  %fill = icmp ne i32 %f, 0
  br label %outer
outer:
  %i = phi i64 [ 0, %filled ], [ %next_i, %next_outer ]
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %next_j, %inner ]
  call void @prepare(i1 %fill, i64 %i, i64 %j)
  call void @test_case()
  %next_j = add i64 %j, 4
  %inner_done = icmp ugt i64 %next_j, 256
  br i1 %inner_done, label %next_outer, label %inner
next_outer:
  ; Every bit of the first, every fourth of the second, 256 for none.
  %next_i = add i64 %i, 1
  %outer_done = icmp ugt i64 %next_i, 256
  br i1 %outer_done, label %next_filled, label %outer
next_filled:
  %next_f = add i32 %f, 1
  %filled_done = icmp eq i32 %next_f, 2
  br i1 %filled_done, label %exit, label %filled
exit:
  %failures = load i32, ptr @failures
  ret i32 %failures
}
