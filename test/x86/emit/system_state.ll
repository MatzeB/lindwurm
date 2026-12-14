; The intrinsics that read and write processor state other than the caches and
; the vector registers: system_state_asm.mi shows their assembly and
; system_state_check.ll runs those that user code may run.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @llvm.x86.xgetbv(i32)
declare void @llvm.x86.xsetbv(i32, i32, i32)

define i64 @extended_control(i32 %register) {
  %value = call i64 @llvm.x86.xgetbv(i32 %register)
  ret i64 %value
}

; Two equal reads stay two, on their side of the store and the write.
define i64 @change_control(i64 %value, ptr %p) {
  %before = call i64 @llvm.x86.xgetbv(i32 0)
  store i64 %value, ptr %p, align 8
  %high64 = lshr i64 %value, 32
  %high = trunc i64 %high64 to i32
  %low = trunc i64 %value to i32
  call void @llvm.x86.xsetbv(i32 0, i32 %high, i32 %low)
  %after = call i64 @llvm.x86.xgetbv(i32 0)
  %changed = xor i64 %before, %after
  ret i64 %changed
}

define void @discard_control() {
  %value = call i64 @llvm.x86.xgetbv(i32 1)
  ret void
}
