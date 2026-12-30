target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Each function takes two i64 and returns one, so that the checker calls
; them all alike; the overflow bit reaches a branch, a select, a stored
; byte or the result.

declare { i64, i1 } @llvm.sadd.with.overflow.i64(i64, i64)
declare { i64, i1 } @llvm.ssub.with.overflow.i64(i64, i64)
declare { i32, i1 } @llvm.usub.with.overflow.i32(i32, i32)
declare { i32, i1 } @llvm.uadd.with.overflow.i32(i32, i32)
declare { i64, i1 } @llvm.umul.with.overflow.i64(i64, i64)
declare { i64, i1 } @llvm.smul.with.overflow.i64(i64, i64)
declare { i32, i1 } @llvm.smul.with.overflow.i32(i32, i32)
declare { i32, i1 } @llvm.umul.with.overflow.i32(i32, i32)
declare { i8, i1 } @llvm.sadd.with.overflow.i8(i8, i8)
declare { i16, i1 } @llvm.umul.with.overflow.i16(i16, i16)
declare { i1, i1 } @llvm.ssub.with.overflow.i1(i1, i1)

define i64 @add_branch(i64 %a, i64 %b) {
  %pair = call { i64, i1 } @llvm.sadd.with.overflow.i64(i64 %a, i64 %b)
  %sum = extractvalue { i64, i1 } %pair, 0
  %bad = extractvalue { i64, i1 } %pair, 1
  br i1 %bad, label %over, label %ok
over:
  ret i64 77
ok:
  ret i64 %sum
}

define i64 @sub_branch(i64 %a, i64 %b) {
  %pair = call { i64, i1 } @llvm.ssub.with.overflow.i64(i64 %b, i64 %a)
  %diff = extractvalue { i64, i1 } %pair, 0
  %bad = extractvalue { i64, i1 } %pair, 1
  br i1 %bad, label %over, label %ok
over:
  ret i64 78
ok:
  ret i64 %diff
}

define i64 @clamped_sub(i64 %a, i64 %b) {
  %x = trunc i64 %a to i32
  %y = trunc i64 %b to i32
  %pair = call { i32, i1 } @llvm.usub.with.overflow.i32(i32 %x, i32 %y)
  %diff = extractvalue { i32, i1 } %pair, 0
  %bad = extractvalue { i32, i1 } %pair, 1
  %r = select i1 %bad, i32 0, i32 %diff
  %w = zext i32 %r to i64
  ret i64 %w
}

define i64 @stored_flag(i64 %a, i64 %b) {
  %slot = alloca i8
  %x = trunc i64 %a to i32
  %y = trunc i64 %b to i32
  %pair = call { i32, i1 } @llvm.uadd.with.overflow.i32(i32 %x, i32 %y)
  %sum = extractvalue { i32, i1 } %pair, 0
  %bad = extractvalue { i32, i1 } %pair, 1
  %byte = zext i1 %bad to i8
  store volatile i8 %byte, ptr %slot
  br i1 %bad, label %over, label %ok
over:
  %back = load volatile i8, ptr %slot
  %flag = zext i8 %back to i64
  %high = shl i64 %flag, 40
  ret i64 %high
ok:
  %w = zext i32 %sum to i64
  ret i64 %w
}

define i64 @umul_branch(i64 %a, i64 %b) {
  %pair = call { i64, i1 } @llvm.umul.with.overflow.i64(i64 %a, i64 %b)
  %p = extractvalue { i64, i1 } %pair, 0
  %bad = extractvalue { i64, i1 } %pair, 1
  br i1 %bad, label %over, label %ok
over:
  ret i64 79
ok:
  ret i64 %p
}

define i64 @smul_select(i64 %a, i64 %b) {
  %pair = call { i64, i1 } @llvm.smul.with.overflow.i64(i64 %a, i64 %b)
  %p = extractvalue { i64, i1 } %pair, 0
  %bad = extractvalue { i64, i1 } %pair, 1
  %r = select i1 %bad, i64 80, i64 %p
  ret i64 %r
}

define i64 @smul32_branch(i64 %a, i64 %b) {
  %x = trunc i64 %a to i32
  %y = trunc i64 %b to i32
  %pair = call { i32, i1 } @llvm.smul.with.overflow.i32(i32 %x, i32 %y)
  %p = extractvalue { i32, i1 } %pair, 0
  %bad = extractvalue { i32, i1 } %pair, 1
  br i1 %bad, label %over, label %ok
over:
  ret i64 81
ok:
  %w = sext i32 %p to i64
  ret i64 %w
}

define i64 @umul32_flag(i64 %a, i64 %b) {
  %x = trunc i64 %a to i32
  %y = trunc i64 %b to i32
  %pair = call { i32, i1 } @llvm.umul.with.overflow.i32(i32 %x, i32 %y)
  %p = extractvalue { i32, i1 } %pair, 0
  %bad = extractvalue { i32, i1 } %pair, 1
  %w = zext i32 %p to i64
  %f = zext i1 %bad to i64
  %high = shl i64 %f, 32
  %r = or i64 %w, %high
  ret i64 %r
}

define i64 @narrow(i64 %a, i64 %b) {
  %x8 = trunc i64 %a to i8
  %y8 = trunc i64 %b to i8
  %p8 = call { i8, i1 } @llvm.sadd.with.overflow.i8(i8 %x8, i8 %y8)
  %s8 = extractvalue { i8, i1 } %p8, 0
  %o8 = extractvalue { i8, i1 } %p8, 1
  %x16 = trunc i64 %a to i16
  %y16 = trunc i64 %b to i16
  %p16 = call { i16, i1 } @llvm.umul.with.overflow.i16(i16 %x16, i16 %y16)
  %s16 = extractvalue { i16, i1 } %p16, 0
  %o16 = extractvalue { i16, i1 } %p16, 1
  %x1 = trunc i64 %a to i1
  %y1 = trunc i64 %b to i1
  %p1 = call { i1, i1 } @llvm.ssub.with.overflow.i1(i1 %x1, i1 %y1)
  %s1 = extractvalue { i1, i1 } %p1, 0
  %o1 = extractvalue { i1, i1 } %p1, 1
  %w8 = zext i8 %s8 to i64
  %w16 = zext i16 %s16 to i64
  %w16s = shl i64 %w16, 8
  %w1 = zext i1 %s1 to i64
  %w1s = shl i64 %w1, 24
  %f8 = zext i1 %o8 to i64
  %f8s = shl i64 %f8, 32
  %f16 = zext i1 %o16 to i64
  %f16s = shl i64 %f16, 33
  %f1 = zext i1 %o1 to i64
  %f1s = shl i64 %f1, 34
  %r1 = or i64 %w8, %w16s
  %r2 = or i64 %r1, %w1s
  %r3 = or i64 %r2, %f8s
  %r4 = or i64 %r3, %f16s
  %r5 = or i64 %r4, %f1s
  ret i64 %r5
}
