; pdep and pext: BMI2's PDEP and PEXT where the function has BMI2, of
; i8 and i16 in 32-bit registers, with a mask read from memory; elsewhere
; (the _soft functions) LLVM's expansion into shifts, ANDs and XORs.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i8 @pdep8(i8 %x, i8 %m) #0 {
  %r = call i8 @llvm.pdep.i8(i8 %x, i8 %m)
  ret i8 %r
}

define i16 @pdep16(i16 %x, i16 %m) #0 {
  %r = call i16 @llvm.pdep.i16(i16 %x, i16 %m)
  ret i16 %r
}

define i32 @pdep32(i32 %x, i32 %m) #0 {
  %r = call i32 @llvm.pdep.i32(i32 %x, i32 %m)
  ret i32 %r
}

define i64 @pdep64(i64 %x, i64 %m) #0 {
  %r = call i64 @llvm.pdep.i64(i64 %x, i64 %m)
  ret i64 %r
}

define i8 @pext8(i8 %x, i8 %m) #0 {
  %r = call i8 @llvm.pext.i8(i8 %x, i8 %m)
  ret i8 %r
}

define i16 @pext16(i16 %x, i16 %m) #0 {
  %r = call i16 @llvm.pext.i16(i16 %x, i16 %m)
  ret i16 %r
}

define i32 @pext32(i32 %x, i32 %m) #0 {
  %r = call i32 @llvm.pext.i32(i32 %x, i32 %m)
  ret i32 %r
}

define i64 @pext64(i64 %x, i64 %m) #0 {
  %r = call i64 @llvm.pext.i64(i64 %x, i64 %m)
  ret i64 %r
}

define i8 @pdep8_soft(i8 %x, i8 %m) #1 {
  %r = call i8 @llvm.pdep.i8(i8 %x, i8 %m)
  ret i8 %r
}

define i16 @pdep16_soft(i16 %x, i16 %m) #1 {
  %r = call i16 @llvm.pdep.i16(i16 %x, i16 %m)
  ret i16 %r
}

define i32 @pdep32_soft(i32 %x, i32 %m) #1 {
  %r = call i32 @llvm.pdep.i32(i32 %x, i32 %m)
  ret i32 %r
}

define i64 @pdep64_soft(i64 %x, i64 %m) #1 {
  %r = call i64 @llvm.pdep.i64(i64 %x, i64 %m)
  ret i64 %r
}

define i8 @pext8_soft(i8 %x, i8 %m) #1 {
  %r = call i8 @llvm.pext.i8(i8 %x, i8 %m)
  ret i8 %r
}

define i16 @pext16_soft(i16 %x, i16 %m) #1 {
  %r = call i16 @llvm.pext.i16(i16 %x, i16 %m)
  ret i16 %r
}

define i32 @pext32_soft(i32 %x, i32 %m) #1 {
  %r = call i32 @llvm.pext.i32(i32 %x, i32 %m)
  ret i32 %r
}

define i64 @pext64_soft(i64 %x, i64 %m) #1 {
  %r = call i64 @llvm.pext.i64(i64 %x, i64 %m)
  ret i64 %r
}

; The mask's load is the memory operand, of the full width only.
define i32 @pdep32_mask_load(i32 %x, ptr %p) #0 {
  %m = load i32, ptr %p
  %r = call i32 @llvm.pdep.i32(i32 %x, i32 %m)
  ret i32 %r
}

define i64 @pext64_mask_load(i64 %x, ptr %p) #0 {
  %m = load i64, ptr %p
  %r = call i64 @llvm.pext.i64(i64 %x, i64 %m)
  ret i64 %r
}

; PDEP's source operand has no memory form.
define i64 @pdep64_source_load(ptr %p, i64 %m) #0 {
  %x = load i64, ptr %p
  %r = call i64 @llvm.pdep.i64(i64 %x, i64 %m)
  ret i64 %r
}

; A narrow mask is zero-extended for PEXT, so its load stays apart.
define i16 @pext16_mask_load(i16 %x, ptr %p) #0 {
  %m = load i16, ptr %p
  %r = call i16 @llvm.pext.i16(i16 %x, i16 %m)
  ret i16 %r
}

; The folded load reads the mask before the store overwrites it.
define i64 @pext64_store_between(i64 %x, ptr %p) #0 {
  %m = load i64, ptr %p
  store i64 0, ptr %p
  %r = call i64 @llvm.pext.i64(i64 %x, i64 %m)
  ret i64 %r
}

; A volatile load stays an instruction of its own.
define i32 @pext32_volatile_mask(i32 %x, ptr %p) #0 {
  %m = load volatile i32, ptr %p
  %r = call i32 @llvm.pext.i32(i32 %x, i32 %m)
  ret i32 %r
}

; A constant mask is a register.
define i32 @pext32_constant_mask(i32 %x) #0 {
  %r = call i32 @llvm.pext.i32(i32 %x, i32 61680)
  ret i32 %r
}

; The expansion at an odd width.
define i24 @pext24_soft(i24 %x, i24 %m) #1 {
  %r = call i24 @llvm.pext.i24(i24 %x, i24 %m)
  ret i24 %r
}

define i24 @pdep24_soft(i24 %x, i24 %m) #1 {
  %r = call i24 @llvm.pdep.i24(i24 %x, i24 %m)
  ret i24 %r
}

declare i8 @llvm.pdep.i8(i8, i8)
declare i16 @llvm.pdep.i16(i16, i16)
declare i24 @llvm.pdep.i24(i24, i24)
declare i32 @llvm.pdep.i32(i32, i32)
declare i64 @llvm.pdep.i64(i64, i64)
declare i8 @llvm.pext.i8(i8, i8)
declare i16 @llvm.pext.i16(i16, i16)
declare i24 @llvm.pext.i24(i24, i24)
declare i32 @llvm.pext.i32(i32, i32)
declare i64 @llvm.pext.i64(i64, i64)

attributes #0 = { nounwind "target-features"="+bmi2" }
attributes #1 = { nounwind }
