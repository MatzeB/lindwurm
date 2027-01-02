target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of population_counts.ll and its llc copy (`ref_`) on
; 32 bytes from a linear congruential sequence, some rounds all zeros or all
; ones, and reports each function whose results differ.

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare i4 @count_i4(ptr)
declare i4 @ref_count_i4(ptr)
declare i8 @count_i8(ptr)
declare i8 @ref_count_i8(ptr)
declare i13 @count_i13(ptr)
declare i13 @ref_count_i13(ptr)
declare i16 @count_i16(ptr)
declare i16 @ref_count_i16(ptr)
declare i20 @count_i20(ptr)
declare i20 @ref_count_i20(ptr)
declare i32 @count_i32(ptr)
declare i32 @ref_count_i32(ptr)
declare i33 @count_i33(ptr)
declare i33 @ref_count_i33(ptr)
declare i64 @count_i64(ptr)
declare i64 @ref_count_i64(ptr)
declare i128 @count_i128(ptr)
declare i128 @ref_count_i128(ptr)
declare void @count_v8i8(ptr, ptr)
declare void @ref_count_v8i8(ptr, ptr)
declare void @count_v16i8(ptr, ptr)
declare void @ref_count_v16i8(ptr, ptr)
declare void @count_v4i16(ptr, ptr)
declare void @ref_count_v4i16(ptr, ptr)
declare void @count_v8i16(ptr, ptr)
declare void @ref_count_v8i16(ptr, ptr)
declare void @count_v2i32(ptr, ptr)
declare void @ref_count_v2i32(ptr, ptr)
declare void @count_v4i32(ptr, ptr)
declare void @ref_count_v4i32(ptr, ptr)
declare void @count_v2i64(ptr, ptr)
declare void @ref_count_v2i64(ptr, ptr)
declare void @count_v8i32(ptr, ptr)
declare void @ref_count_v8i32(ptr, ptr)
@n_count_i4 = private constant [9 x i8] c"count_i4\00"
@n_count_i8 = private constant [9 x i8] c"count_i8\00"
@n_count_i13 = private constant [10 x i8] c"count_i13\00"
@n_count_i16 = private constant [10 x i8] c"count_i16\00"
@n_count_i20 = private constant [10 x i8] c"count_i20\00"
@n_count_i32 = private constant [10 x i8] c"count_i32\00"
@n_count_i33 = private constant [10 x i8] c"count_i33\00"
@n_count_i64 = private constant [10 x i8] c"count_i64\00"
@n_count_i128 = private constant [11 x i8] c"count_i128\00"
@n_count_v8i8 = private constant [11 x i8] c"count_v8i8\00"
@n_count_v16i8 = private constant [12 x i8] c"count_v16i8\00"
@n_count_v4i16 = private constant [12 x i8] c"count_v4i16\00"
@n_count_v8i16 = private constant [12 x i8] c"count_v8i16\00"
@n_count_v2i32 = private constant [12 x i8] c"count_v2i32\00"
@n_count_v4i32 = private constant [12 x i8] c"count_v4i32\00"
@n_count_v2i64 = private constant [12 x i8] c"count_v2i64\00"
@n_count_v8i32 = private constant [12 x i8] c"count_v8i32\00"

define internal i32 @check(i1 %same, ptr %name) {
  br i1 %same, label %ok, label %bad
ok:
  ret i32 0
bad:
  %p = call i32 @puts(ptr %name)
  ret i32 1
}

define internal void @fill(ptr %a, i32 %round) {
entry:
  %kind = and i32 %round, 7
  %seed = mul i32 %round, 1103515245
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %s = phi i32 [ %seed, %entry ], [ %s.mul, %loop ]
  %s.add = add i32 %s, 12345
  %s.mul = mul i32 %s.add, 1103515245
  %hi = lshr i32 %s.mul, 16
  %x = trunc i32 %hi to i8
  %zero = icmp eq i32 %kind, 0
  %ones = icmp eq i32 %kind, 1
  %x1 = select i1 %zero, i8 0, i8 %x
  %x2 = select i1 %ones, i8 -1, i8 %x1
  %pa = getelementptr i8, ptr %a, i64 %i
  store i8 %x2, ptr %pa
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, 32
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define i32 @main() {
entry:
  %a = alloca [32 x i8], align 16
  %r1 = alloca [32 x i8], align 16
  %r2 = alloca [32 x i8], align 16
  br label %loop
loop:
  %round = phi i32 [ 0, %entry ], [ %round.next, %loop ]
  %fails = phi i32 [ 0, %entry ], [ %f.last, %loop ]
  call void @fill(ptr %a, i32 %round)
  %o0 = call i4 @count_i4(ptr %a)
  %e0r = call i4 @ref_count_i4(ptr %a)
  %e0 = icmp eq i4 %o0, %e0r
  %c0 = call i32 @check(i1 %e0, ptr @n_count_i4)
  %f0 = add i32 %fails, %c0
  %o1 = call i8 @count_i8(ptr %a)
  %e1r = call i8 @ref_count_i8(ptr %a)
  %e1 = icmp eq i8 %o1, %e1r
  %c1 = call i32 @check(i1 %e1, ptr @n_count_i8)
  %f1 = add i32 %f0, %c1
  %o2 = call i13 @count_i13(ptr %a)
  %e2r = call i13 @ref_count_i13(ptr %a)
  %e2 = icmp eq i13 %o2, %e2r
  %c2 = call i32 @check(i1 %e2, ptr @n_count_i13)
  %f2 = add i32 %f1, %c2
  %o3 = call i16 @count_i16(ptr %a)
  %e3r = call i16 @ref_count_i16(ptr %a)
  %e3 = icmp eq i16 %o3, %e3r
  %c3 = call i32 @check(i1 %e3, ptr @n_count_i16)
  %f3 = add i32 %f2, %c3
  %o4 = call i20 @count_i20(ptr %a)
  %e4r = call i20 @ref_count_i20(ptr %a)
  %e4 = icmp eq i20 %o4, %e4r
  %c4 = call i32 @check(i1 %e4, ptr @n_count_i20)
  %f4 = add i32 %f3, %c4
  %o5 = call i32 @count_i32(ptr %a)
  %e5r = call i32 @ref_count_i32(ptr %a)
  %e5 = icmp eq i32 %o5, %e5r
  %c5 = call i32 @check(i1 %e5, ptr @n_count_i32)
  %f5 = add i32 %f4, %c5
  %o6 = call i33 @count_i33(ptr %a)
  %e6r = call i33 @ref_count_i33(ptr %a)
  %e6 = icmp eq i33 %o6, %e6r
  %c6 = call i32 @check(i1 %e6, ptr @n_count_i33)
  %f6 = add i32 %f5, %c6
  %o7 = call i64 @count_i64(ptr %a)
  %e7r = call i64 @ref_count_i64(ptr %a)
  %e7 = icmp eq i64 %o7, %e7r
  %c7 = call i32 @check(i1 %e7, ptr @n_count_i64)
  %f7 = add i32 %f6, %c7
  %o8 = call i128 @count_i128(ptr %a)
  %e8r = call i128 @ref_count_i128(ptr %a)
  %e8 = icmp eq i128 %o8, %e8r
  %c8 = call i32 @check(i1 %e8, ptr @n_count_i128)
  %f8 = add i32 %f7, %c8
  call void @count_v8i8(ptr %a, ptr %r1)
  call void @ref_count_v8i8(ptr %a, ptr %r2)
  %m9 = call i32 @memcmp(ptr %r1, ptr %r2, i64 8)
  %e9 = icmp eq i32 %m9, 0
  %c9 = call i32 @check(i1 %e9, ptr @n_count_v8i8)
  %f9 = add i32 %f8, %c9
  call void @count_v16i8(ptr %a, ptr %r1)
  call void @ref_count_v16i8(ptr %a, ptr %r2)
  %m10 = call i32 @memcmp(ptr %r1, ptr %r2, i64 16)
  %e10 = icmp eq i32 %m10, 0
  %c10 = call i32 @check(i1 %e10, ptr @n_count_v16i8)
  %f10 = add i32 %f9, %c10
  call void @count_v4i16(ptr %a, ptr %r1)
  call void @ref_count_v4i16(ptr %a, ptr %r2)
  %m11 = call i32 @memcmp(ptr %r1, ptr %r2, i64 8)
  %e11 = icmp eq i32 %m11, 0
  %c11 = call i32 @check(i1 %e11, ptr @n_count_v4i16)
  %f11 = add i32 %f10, %c11
  call void @count_v8i16(ptr %a, ptr %r1)
  call void @ref_count_v8i16(ptr %a, ptr %r2)
  %m12 = call i32 @memcmp(ptr %r1, ptr %r2, i64 16)
  %e12 = icmp eq i32 %m12, 0
  %c12 = call i32 @check(i1 %e12, ptr @n_count_v8i16)
  %f12 = add i32 %f11, %c12
  call void @count_v2i32(ptr %a, ptr %r1)
  call void @ref_count_v2i32(ptr %a, ptr %r2)
  %m13 = call i32 @memcmp(ptr %r1, ptr %r2, i64 8)
  %e13 = icmp eq i32 %m13, 0
  %c13 = call i32 @check(i1 %e13, ptr @n_count_v2i32)
  %f13 = add i32 %f12, %c13
  call void @count_v4i32(ptr %a, ptr %r1)
  call void @ref_count_v4i32(ptr %a, ptr %r2)
  %m14 = call i32 @memcmp(ptr %r1, ptr %r2, i64 16)
  %e14 = icmp eq i32 %m14, 0
  %c14 = call i32 @check(i1 %e14, ptr @n_count_v4i32)
  %f14 = add i32 %f13, %c14
  call void @count_v2i64(ptr %a, ptr %r1)
  call void @ref_count_v2i64(ptr %a, ptr %r2)
  %m15 = call i32 @memcmp(ptr %r1, ptr %r2, i64 16)
  %e15 = icmp eq i32 %m15, 0
  %c15 = call i32 @check(i1 %e15, ptr @n_count_v2i64)
  %f15 = add i32 %f14, %c15
  call void @count_v8i32(ptr %a, ptr %r1)
  call void @ref_count_v8i32(ptr %a, ptr %r2)
  %m16 = call i32 @memcmp(ptr %r1, ptr %r2, i64 32)
  %e16 = icmp eq i32 %m16, 0
  %c16 = call i32 @check(i1 %e16, ptr @n_count_v8i32)
  %f16 = add i32 %f15, %c16
  %f.last = add i32 %f16, 0
  %round.next = add i32 %round, 1
  %done = icmp eq i32 %round.next, 500
  br i1 %done, label %exit, label %loop
exit:
  %capped = call i32 @llvm.umin.i32(i32 %f.last, i32 100)
  ret i32 %capped
}

declare i32 @llvm.umin.i32(i32, i32)
