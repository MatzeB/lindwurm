; llvm.x86.bmi.bzhi, which only code compiled for BMI2 calls, is BZHI as
; llc selects it. bzhi_asm.mi holds the assembly.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define i64 @bzhi64(i64 %x, i64 %n) #1 {
  %r = call i64 @llvm.x86.bmi.bzhi.64(i64 %x, i64 %n)
  ret i64 %r
}

define i32 @bzhi32(i32 %x, i32 %n) #1 {
  %r = call i32 @llvm.x86.bmi.bzhi.32(i32 %x, i32 %n)
  ret i32 %r
}

declare i64 @llvm.x86.bmi.bzhi.64(i64, i64)
declare i32 @llvm.x86.bmi.bzhi.32(i32, i32)

attributes #1 = { "target-features"="+bmi2" }
