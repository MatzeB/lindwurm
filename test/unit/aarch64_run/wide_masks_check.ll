target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of wide_masks.ll and its llc copy (`ref_`) on two
; buffers of 128 bytes filled from a linear congruential sequence, some
; rounds with equal buffers, and reports each function whose results
; differ.

declare i32 @puts(ptr)
declare i32 @any32(ptr, ptr)
declare i32 @ref_any32(ptr, ptr)
declare i32 @any32_words(ptr, ptr)
declare i32 @ref_any32_words(ptr, ptr)
declare i32 @none64(ptr, ptr)
declare i32 @ref_none64(ptr, ptr)
declare i32 @all32(ptr, ptr)
declare i32 @ref_all32(ptr, ptr)
declare i32 @parity32(ptr, ptr)
declare i32 @ref_parity32(ptr, ptr)
declare i32 @bits32(ptr, ptr)
declare i32 @ref_bits32(ptr, ptr)
declare i64 @bits64(ptr, ptr)
declare i64 @ref_bits64(ptr, ptr)
declare i64 @bits33(ptr, ptr)
declare i64 @ref_bits33(ptr, ptr)
declare i64 @bits40(ptr, ptr)
declare i64 @ref_bits40(ptr, ptr)
declare i64 @bits48(ptr, ptr)
declare i64 @ref_bits48(ptr, ptr)
declare i64 @bits63(ptr, ptr)
declare i64 @ref_bits63(ptr, ptr)
declare i32 @count20(ptr, ptr)
declare i32 @ref_count20(ptr, ptr)
@n_any32 = private constant [6 x i8] c"any32\00"
@n_any32_words = private constant [12 x i8] c"any32_words\00"
@n_none64 = private constant [7 x i8] c"none64\00"
@n_all32 = private constant [6 x i8] c"all32\00"
@n_parity32 = private constant [9 x i8] c"parity32\00"
@n_bits32 = private constant [7 x i8] c"bits32\00"
@n_bits64 = private constant [7 x i8] c"bits64\00"
@n_bits33 = private constant [7 x i8] c"bits33\00"
@n_bits40 = private constant [7 x i8] c"bits40\00"
@n_bits48 = private constant [7 x i8] c"bits48\00"
@n_bits63 = private constant [7 x i8] c"bits63\00"
@n_count20 = private constant [8 x i8] c"count20\00"

define internal i32 @check(i1 %same, ptr %name) {
  br i1 %same, label %ok, label %bad
ok:
  ret i32 0
bad:
  %p = call i32 @puts(ptr %name)
  ret i32 1
}

define internal void @fill(ptr %a, ptr %b, i32 %round) {
entry:
  %seed = mul i32 %round, 1103515245
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %s = phi i32 [ %seed, %entry ], [ %s.next, %loop ]
  %s.next = add i32 %s, 12345
  %s.mul = mul i32 %s.next, 1103515245
  %hi = lshr i32 %s.mul, 16
  %x = trunc i32 %hi to i8
  %lo = lshr i32 %s.mul, 24
  %y0 = trunc i32 %lo to i8
  ; Every fourth round the second buffer equals the first in most bytes.
  %r4 = and i32 %round, 3
  %near = icmp eq i32 %r4, 0
  %rare = and i32 %s.mul, 255
  %keep = icmp ugt i32 %rare, 2
  %same = and i1 %near, %keep
  %y = select i1 %same, i8 %x, i8 %y0
  %pa = getelementptr i8, ptr %a, i64 %i
  %pb = getelementptr i8, ptr %b, i64 %i
  store i8 %x, ptr %pa
  store i8 %y, ptr %pb
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, 128
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define i32 @main() {
entry:
  %a = alloca [128 x i8], align 16
  %b = alloca [128 x i8], align 16
  br label %loop
loop:
  %round = phi i32 [ 0, %entry ], [ %round.next, %loop ]
  %fails = phi i32 [ 0, %entry ], [ %f.last, %loop ]
  call void @fill(ptr %a, ptr %b, i32 %round)
  %o0 = call i32 @any32(ptr %a, ptr %b)
  %r0 = call i32 @ref_any32(ptr %a, ptr %b)
  %e0 = icmp eq i32 %o0, %r0
  %c0 = call i32 @check(i1 %e0, ptr @n_any32)
  %f0 = add i32 %fails, %c0
  %o1 = call i32 @any32_words(ptr %a, ptr %b)
  %r1 = call i32 @ref_any32_words(ptr %a, ptr %b)
  %e1 = icmp eq i32 %o1, %r1
  %c1 = call i32 @check(i1 %e1, ptr @n_any32_words)
  %f1 = add i32 %f0, %c1
  %o2 = call i32 @none64(ptr %a, ptr %b)
  %r2 = call i32 @ref_none64(ptr %a, ptr %b)
  %e2 = icmp eq i32 %o2, %r2
  %c2 = call i32 @check(i1 %e2, ptr @n_none64)
  %f2 = add i32 %f1, %c2
  %o3 = call i32 @all32(ptr %a, ptr %b)
  %r3 = call i32 @ref_all32(ptr %a, ptr %b)
  %e3 = icmp eq i32 %o3, %r3
  %c3 = call i32 @check(i1 %e3, ptr @n_all32)
  %f3 = add i32 %f2, %c3
  %o4 = call i32 @parity32(ptr %a, ptr %b)
  %r4 = call i32 @ref_parity32(ptr %a, ptr %b)
  %e4 = icmp eq i32 %o4, %r4
  %c4 = call i32 @check(i1 %e4, ptr @n_parity32)
  %f4 = add i32 %f3, %c4
  %o5 = call i32 @bits32(ptr %a, ptr %b)
  %r5 = call i32 @ref_bits32(ptr %a, ptr %b)
  %e5 = icmp eq i32 %o5, %r5
  %c5 = call i32 @check(i1 %e5, ptr @n_bits32)
  %f5 = add i32 %f4, %c5
  %o6 = call i64 @bits64(ptr %a, ptr %b)
  %r6 = call i64 @ref_bits64(ptr %a, ptr %b)
  %e6 = icmp eq i64 %o6, %r6
  %c6 = call i32 @check(i1 %e6, ptr @n_bits64)
  %f6 = add i32 %f5, %c6
  %o7 = call i32 @count20(ptr %a, ptr %b)
  %r7 = call i32 @ref_count20(ptr %a, ptr %b)
  %e7 = icmp eq i32 %o7, %r7
  %c7 = call i32 @check(i1 %e7, ptr @n_count20)
  %f7 = add i32 %f6, %c7
  %o8 = call i64 @bits33(ptr %a, ptr %b)
  %r8 = call i64 @ref_bits33(ptr %a, ptr %b)
  %e8 = icmp eq i64 %o8, %r8
  %c8 = call i32 @check(i1 %e8, ptr @n_bits33)
  %f8 = add i32 %f7, %c8
  %o9 = call i64 @bits40(ptr %a, ptr %b)
  %r9 = call i64 @ref_bits40(ptr %a, ptr %b)
  %e9 = icmp eq i64 %o9, %r9
  %c9 = call i32 @check(i1 %e9, ptr @n_bits40)
  %f9 = add i32 %f8, %c9
  %o10 = call i64 @bits48(ptr %a, ptr %b)
  %r10 = call i64 @ref_bits48(ptr %a, ptr %b)
  %e10 = icmp eq i64 %o10, %r10
  %c10 = call i32 @check(i1 %e10, ptr @n_bits48)
  %f10 = add i32 %f9, %c10
  %o11 = call i64 @bits63(ptr %a, ptr %b)
  %r11 = call i64 @ref_bits63(ptr %a, ptr %b)
  %e11 = icmp eq i64 %o11, %r11
  %c11 = call i32 @check(i1 %e11, ptr @n_bits63)
  %f11 = add i32 %f10, %c11
  %f.last = add i32 %f11, 0
  %round.next = add i32 %round, 1
  %done = icmp eq i32 %round.next, 2000
  br i1 %done, label %exit, label %loop
exit:
  %capped = call i32 @llvm.umin.i32(i32 %f.last, i32 100)
  ret i32 %capped
}

declare i32 @llvm.umin.i32(i32, i32)
