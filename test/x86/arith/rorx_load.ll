; RORX reads the value it rotates by a constant from memory where that
; load is the rotate's alone, as llc folds it, for the intrinsics and for
; the OR of two shifts.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i64 @rotl64_load(ptr %p) #0 {
  %x = load i64, ptr %p
  %r = call i64 @llvm.fshl.i64(i64 %x, i64 %x, i64 17)
  ret i64 %r
}

define i32 @rotr32_load(ptr %p) #0 {
  %x = load i32, ptr %p
  %r = call i32 @llvm.fshr.i32(i32 %x, i32 %x, i32 3)
  ret i32 %r
}

; The OR of opposite shifts, its two shifts absorbed.
define i32 @rotr32_or_load(ptr %p) #0 {
  %x = load i32, ptr %p
  %a = lshr i32 %x, 7
  %b = shl i32 %x, 25
  %r = or i32 %a, %b
  ret i32 %r
}

define i64 @rotl64_or_load(ptr %p, i64 %i) #0 {
  %q = getelementptr i64, ptr %p, i64 %i
  %x = load i64, ptr %q
  %a = shl i64 %x, 9
  %b = lshr i64 %x, 55
  %r = or i64 %b, %a
  ret i64 %r
}

; The rotate moves to the load's state, ahead of the store.
define i64 @rotl64_store_between(ptr %p) #0 {
  %x = load i64, ptr %p
  store i64 0, ptr %p
  %r = call i64 @llvm.fshl.i64(i64 %x, i64 %x, i64 5)
  ret i64 %r
}

; Loads read elsewhere too or narrower stay apart.
define i64 @rotl64_shared(ptr %p) #0 {
  %x = load i64, ptr %p
  %r = call i64 @llvm.fshl.i64(i64 %x, i64 %x, i64 17)
  %s = add i64 %r, %x
  ret i64 %s
}

; A volatile load folds too: RORX reads it once, at its width.
define i32 @rotr32_volatile(ptr %p) #0 {
  %x = load volatile i32, ptr %p
  %r = call i32 @llvm.fshr.i32(i32 %x, i32 %x, i32 3)
  ret i32 %r
}

define i32 @rotr32_of_byte(ptr %p) #0 {
  %b = load i8, ptr %p
  %x = zext i8 %b to i32
  %r = call i32 @llvm.fshr.i32(i32 %x, i32 %x, i32 3)
  ret i32 %r
}

; A sigma of SHA-256: three rotates of one load, each from a register.
define i32 @sigma(ptr %p) #0 {
  %x = load i32, ptr %p
  %a = call i32 @llvm.fshr.i32(i32 %x, i32 %x, i32 2)
  %b = call i32 @llvm.fshr.i32(i32 %x, i32 %x, i32 13)
  %c = call i32 @llvm.fshr.i32(i32 %x, i32 %x, i32 22)
  %ab = xor i32 %a, %b
  %r = xor i32 %ab, %c
  ret i32 %r
}

; A funnel of two different values keeps SHLD.
define i64 @funnel_load(ptr %p, i64 %y) #0 {
  %x = load i64, ptr %p
  %r = call i64 @llvm.fshl.i64(i64 %x, i64 %y, i64 17)
  ret i64 %r
}

; Without BMI2, ROL with its tie, from a register.
define i64 @rotl64_load_rol(ptr %p) #1 {
  %x = load i64, ptr %p
  %r = call i64 @llvm.fshl.i64(i64 %x, i64 %x, i64 17)
  ret i64 %r
}

declare i64 @llvm.fshl.i64(i64, i64, i64)
declare i32 @llvm.fshr.i32(i32, i32, i32)

attributes #0 = { nounwind "target-features"="+bmi2" }
attributes #1 = { nounwind }
