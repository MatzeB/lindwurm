target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Each function takes two i64 and returns one, so that the checker calls
; them all alike: i128 division, counts, reversals, absolute values,
; saturation and funnel shifts.

declare i128 @llvm.abs.i128(i128, i1)
declare i128 @llvm.bitreverse.i128(i128)
declare i128 @llvm.bswap.i128(i128)
declare i128 @llvm.ctlz.i128(i128, i1)
declare i128 @llvm.ctpop.i128(i128)
declare i128 @llvm.cttz.i128(i128, i1)
declare i128 @llvm.fshl.i128(i128, i128, i128)
declare i128 @llvm.fshr.i128(i128, i128, i128)
declare i128 @llvm.sadd.sat.i128(i128, i128)
declare i128 @llvm.ssub.sat.i128(i128, i128)
declare i128 @llvm.uadd.sat.i128(i128, i128)
declare i128 @llvm.usub.sat.i128(i128, i128)

define i64 @sdiv_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %d = or i128 %y, 1
  %r = sdiv i128 %x, %d
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @udiv_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %d = or i128 %y, 1
  %r = udiv i128 %x, %d
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @srem_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %d = or i128 %y, 1
  %r = srem i128 %x, %d
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @urem_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %d = or i128 %y, 1
  %r = urem i128 %x, %d
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @ctlz_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %r = call i128 @llvm.ctlz.i128(i128 %x, i1 false)
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @cttz_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %r = call i128 @llvm.cttz.i128(i128 %x, i1 false)
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @bswap_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %r = call i128 @llvm.bswap.i128(i128 %x)
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @bitreverse_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %r = call i128 @llvm.bitreverse.i128(i128 %x)
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @ctpop_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %r = call i128 @llvm.ctpop.i128(i128 %x)
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @abs_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %r = call i128 @llvm.abs.i128(i128 %x, i1 false)
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @uadd_sat_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %r = call i128 @llvm.uadd.sat.i128(i128 %x, i128 %y)
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @usub_sat_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %r = call i128 @llvm.usub.sat.i128(i128 %x, i128 %y)
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @sadd_sat_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %r = call i128 @llvm.sadd.sat.i128(i128 %x, i128 %y)
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @ssub_sat_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %r = call i128 @llvm.ssub.sat.i128(i128 %x, i128 %y)
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @fshl_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %c = and i128 %hb, 255
  %r = call i128 @llvm.fshl.i128(i128 %x, i128 %y, i128 %c)
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}

define i64 @fshr_128(i64 %a, i64 %b) {
  %ha = zext i64 %a to i128
  %hb = zext i64 %b to i128
  %sa = shl i128 %ha, 64
  %x = or i128 %sa, %hb
  %y0 = mul i128 %x, 340282366920938463463374607431768211297
  %y = xor i128 %y0, %ha
  %c = and i128 %hb, 255
  %r = call i128 @llvm.fshr.i128(i128 %x, i128 %y, i128 %c)
  %lo = trunc i128 %r to i64
  %hs = lshr i128 %r, 64
  %hi = trunc i128 %hs to i64
  %f = xor i64 %lo, %hi
  %g = mul i64 %hi, 3
  %h = add i64 %f, %g
  ret i64 %h
}
