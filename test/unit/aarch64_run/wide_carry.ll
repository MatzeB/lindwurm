target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Each function takes two i64 and returns one, so that the checker calls
; them all alike: i128 carry chains, compares and their overflow bits.

declare { i128, i1 } @llvm.uadd.with.overflow.i128(i128, i128)
declare { i128, i1 } @llvm.usub.with.overflow.i128(i128, i128)
declare { i128, i1 } @llvm.sadd.with.overflow.i128(i128, i128)
declare { i128, i1 } @llvm.ssub.with.overflow.i128(i128, i128)
declare { i128, i1 } @llvm.umul.with.overflow.i128(i128, i128)
declare { i128, i1 } @llvm.smul.with.overflow.i128(i128, i128)

define i64 @add128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %r = add i128 %x, %y
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  ret i64 %f
}

define i64 @sub128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %r = sub i128 %y, %x
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  ret i64 %f
}

define i64 @cmp_ult(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %c = icmp ult i128 %x, %y
  br i1 %c, label %t, label %e
t:
  ret i64 1
e:
  %z = zext i1 %c to i64
  ret i64 %z
}

define i64 @cmp_uge(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %c = icmp uge i128 %x, %y
  br i1 %c, label %t, label %e
t:
  ret i64 1
e:
  %z = zext i1 %c to i64
  ret i64 %z
}

define i64 @cmp_slt(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %c = icmp slt i128 %x, %y
  br i1 %c, label %t, label %e
t:
  ret i64 1
e:
  %z = zext i1 %c to i64
  ret i64 %z
}

define i64 @cmp_sge(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %c = icmp sge i128 %x, %y
  br i1 %c, label %t, label %e
t:
  ret i64 1
e:
  %z = zext i1 %c to i64
  ret i64 %z
}

define i64 @cmp_ugt(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %c = icmp ugt i128 %x, %y
  br i1 %c, label %t, label %e
t:
  ret i64 1
e:
  %z = zext i1 %c to i64
  ret i64 %z
}

define i64 @cmp_sle(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %c = icmp sle i128 %x, %y
  br i1 %c, label %t, label %e
t:
  ret i64 1
e:
  %z = zext i1 %c to i64
  ret i64 %z
}

define i64 @count_ult(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %c = icmp ult i128 %x, %y
  %z = zext i1 %c to i64
  %r = add i64 %a, %z
  ret i64 %r
}

define i64 @count_uge(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %c = icmp uge i128 %x, %y
  %z = zext i1 %c to i64
  %r = add i64 %b, %z
  ret i64 %r
}

define i64 @uadd_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %p = call { i128, i1 } @llvm.uadd.with.overflow.i128(i128 %x, i128 %y)
  %r = extractvalue { i128, i1 } %p, 0
  %o = extractvalue { i128, i1 } %p, 1
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %ow = zext i1 %o to i64
  %g = xor i64 %f, %ow
  ret i64 %g
}

define i64 @usub_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %p = call { i128, i1 } @llvm.usub.with.overflow.i128(i128 %x, i128 %y)
  %r = extractvalue { i128, i1 } %p, 0
  %o = extractvalue { i128, i1 } %p, 1
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %ow = zext i1 %o to i64
  %g = xor i64 %f, %ow
  ret i64 %g
}

define i64 @sadd_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %p = call { i128, i1 } @llvm.sadd.with.overflow.i128(i128 %x, i128 %y)
  %r = extractvalue { i128, i1 } %p, 0
  %o = extractvalue { i128, i1 } %p, 1
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %ow = zext i1 %o to i64
  %g = xor i64 %f, %ow
  ret i64 %g
}

define i64 @ssub_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %p = call { i128, i1 } @llvm.ssub.with.overflow.i128(i128 %x, i128 %y)
  %r = extractvalue { i128, i1 } %p, 0
  %o = extractvalue { i128, i1 } %p, 1
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %ow = zext i1 %o to i64
  %g = xor i64 %f, %ow
  ret i64 %g
}

define i64 @umul_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %p = call { i128, i1 } @llvm.umul.with.overflow.i128(i128 %x, i128 %y)
  %r = extractvalue { i128, i1 } %p, 0
  %o = extractvalue { i128, i1 } %p, 1
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %ow = zext i1 %o to i64
  %g = xor i64 %f, %ow
  ret i64 %g
}

define i64 @smul_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %p = call { i128, i1 } @llvm.smul.with.overflow.i128(i128 %x, i128 %y)
  %r = extractvalue { i128, i1 } %p, 0
  %o = extractvalue { i128, i1 } %p, 1
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %ow = zext i1 %o to i64
  %g = xor i64 %f, %ow
  ret i64 %g
}
