; Overflow intrinsics of widths without an x86 instruction that reports the
; overflow in its flags: each function returns the result in the low bits
; and the overflow bit as bit 63.
target triple = "x86_64-unknown-linux-gnu"

define i64 @umul4(i64 %a, i64 %b) {
  %x = trunc i64 %a to i4
  %y = trunc i64 %b to i4
  %pair = call { i4, i1 } @llvm.umul.with.overflow.i4(i4 %x, i4 %y)
  %value = extractvalue { i4, i1 } %pair, 0
  %overflow = extractvalue { i4, i1 } %pair, 1
  %low = zext i4 %value to i64
  %bit = zext i1 %overflow to i64
  %high = shl i64 %bit, 63
  %result = or i64 %low, %high
  ret i64 %result
}

define i64 @smul4(i64 %a, i64 %b) {
  %x = trunc i64 %a to i4
  %y = trunc i64 %b to i4
  %pair = call { i4, i1 } @llvm.smul.with.overflow.i4(i4 %x, i4 %y)
  %value = extractvalue { i4, i1 } %pair, 0
  %overflow = extractvalue { i4, i1 } %pair, 1
  %low = zext i4 %value to i64
  %bit = zext i1 %overflow to i64
  %high = shl i64 %bit, 63
  %result = or i64 %low, %high
  ret i64 %result
}

define i64 @uadd4(i64 %a, i64 %b) {
  %x = trunc i64 %a to i4
  %y = trunc i64 %b to i4
  %pair = call { i4, i1 } @llvm.uadd.with.overflow.i4(i4 %x, i4 %y)
  %value = extractvalue { i4, i1 } %pair, 0
  %overflow = extractvalue { i4, i1 } %pair, 1
  %low = zext i4 %value to i64
  %bit = zext i1 %overflow to i64
  %high = shl i64 %bit, 63
  %result = or i64 %low, %high
  ret i64 %result
}

define i64 @sadd4(i64 %a, i64 %b) {
  %x = trunc i64 %a to i4
  %y = trunc i64 %b to i4
  %pair = call { i4, i1 } @llvm.sadd.with.overflow.i4(i4 %x, i4 %y)
  %value = extractvalue { i4, i1 } %pair, 0
  %overflow = extractvalue { i4, i1 } %pair, 1
  %low = zext i4 %value to i64
  %bit = zext i1 %overflow to i64
  %high = shl i64 %bit, 63
  %result = or i64 %low, %high
  ret i64 %result
}

define i64 @usub4(i64 %a, i64 %b) {
  %x = trunc i64 %a to i4
  %y = trunc i64 %b to i4
  %pair = call { i4, i1 } @llvm.usub.with.overflow.i4(i4 %x, i4 %y)
  %value = extractvalue { i4, i1 } %pair, 0
  %overflow = extractvalue { i4, i1 } %pair, 1
  %low = zext i4 %value to i64
  %bit = zext i1 %overflow to i64
  %high = shl i64 %bit, 63
  %result = or i64 %low, %high
  ret i64 %result
}

define i64 @ssub4(i64 %a, i64 %b) {
  %x = trunc i64 %a to i4
  %y = trunc i64 %b to i4
  %pair = call { i4, i1 } @llvm.ssub.with.overflow.i4(i4 %x, i4 %y)
  %value = extractvalue { i4, i1 } %pair, 0
  %overflow = extractvalue { i4, i1 } %pair, 1
  %low = zext i4 %value to i64
  %bit = zext i1 %overflow to i64
  %high = shl i64 %bit, 63
  %result = or i64 %low, %high
  ret i64 %result
}

define i64 @umul8(i64 %a, i64 %b) {
  %x = trunc i64 %a to i8
  %y = trunc i64 %b to i8
  %pair = call { i8, i1 } @llvm.umul.with.overflow.i8(i8 %x, i8 %y)
  %value = extractvalue { i8, i1 } %pair, 0
  %overflow = extractvalue { i8, i1 } %pair, 1
  %low = zext i8 %value to i64
  %bit = zext i1 %overflow to i64
  %high = shl i64 %bit, 63
  %result = or i64 %low, %high
  ret i64 %result
}

define i64 @smul8(i64 %a, i64 %b) {
  %x = trunc i64 %a to i8
  %y = trunc i64 %b to i8
  %pair = call { i8, i1 } @llvm.smul.with.overflow.i8(i8 %x, i8 %y)
  %value = extractvalue { i8, i1 } %pair, 0
  %overflow = extractvalue { i8, i1 } %pair, 1
  %low = zext i8 %value to i64
  %bit = zext i1 %overflow to i64
  %high = shl i64 %bit, 63
  %result = or i64 %low, %high
  ret i64 %result
}

define i64 @umul16(i64 %a, i64 %b) {
  %x = trunc i64 %a to i16
  %y = trunc i64 %b to i16
  %pair = call { i16, i1 } @llvm.umul.with.overflow.i16(i16 %x, i16 %y)
  %value = extractvalue { i16, i1 } %pair, 0
  %overflow = extractvalue { i16, i1 } %pair, 1
  %low = zext i16 %value to i64
  %bit = zext i1 %overflow to i64
  %high = shl i64 %bit, 63
  %result = or i64 %low, %high
  ret i64 %result
}

define i64 @smul17(i64 %a, i64 %b) {
  %x = trunc i64 %a to i17
  %y = trunc i64 %b to i17
  %pair = call { i17, i1 } @llvm.smul.with.overflow.i17(i17 %x, i17 %y)
  %value = extractvalue { i17, i1 } %pair, 0
  %overflow = extractvalue { i17, i1 } %pair, 1
  %low = zext i17 %value to i64
  %bit = zext i1 %overflow to i64
  %high = shl i64 %bit, 63
  %result = or i64 %low, %high
  ret i64 %result
}

define i64 @uadd33(i64 %a, i64 %b) {
  %x = trunc i64 %a to i33
  %y = trunc i64 %b to i33
  %pair = call { i33, i1 } @llvm.uadd.with.overflow.i33(i33 %x, i33 %y)
  %value = extractvalue { i33, i1 } %pair, 0
  %overflow = extractvalue { i33, i1 } %pair, 1
  %low = zext i33 %value to i64
  %bit = zext i1 %overflow to i64
  %high = shl i64 %bit, 63
  %result = or i64 %low, %high
  ret i64 %result
}

define i64 @ssub63(i64 %a, i64 %b) {
  %x = trunc i64 %a to i63
  %y = trunc i64 %b to i63
  %pair = call { i63, i1 } @llvm.ssub.with.overflow.i63(i63 %x, i63 %y)
  %value = extractvalue { i63, i1 } %pair, 0
  %overflow = extractvalue { i63, i1 } %pair, 1
  %low = zext i63 %value to i64
  %bit = zext i1 %overflow to i64
  %high = shl i64 %bit, 63
  %result = or i64 %low, %high
  ret i64 %result
}

declare { i4, i1 } @llvm.sadd.with.overflow.i4(i4, i4)
declare { i4, i1 } @llvm.smul.with.overflow.i4(i4, i4)
declare { i8, i1 } @llvm.smul.with.overflow.i8(i8, i8)
declare { i17, i1 } @llvm.smul.with.overflow.i17(i17, i17)
declare { i4, i1 } @llvm.ssub.with.overflow.i4(i4, i4)
declare { i63, i1 } @llvm.ssub.with.overflow.i63(i63, i63)
declare { i4, i1 } @llvm.uadd.with.overflow.i4(i4, i4)
declare { i33, i1 } @llvm.uadd.with.overflow.i33(i33, i33)
declare { i4, i1 } @llvm.umul.with.overflow.i4(i4, i4)
declare { i8, i1 } @llvm.umul.with.overflow.i8(i8, i8)
declare { i16, i1 } @llvm.umul.with.overflow.i16(i16, i16)
declare { i4, i1 } @llvm.usub.with.overflow.i4(i4, i4)
