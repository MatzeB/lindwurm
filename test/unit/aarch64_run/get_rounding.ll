target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; llvm.get.rounding after fesetround set a mode, and read again after the
; default is back, against their llc copies.

declare i32 @fesetround(i32)
declare i32 @llvm.get.rounding()

define i32 @rounding_in(i32 %mode) {
  %set = call i32 @fesetround(i32 %mode)
  %r = call i32 @llvm.get.rounding()
  %reset = call i32 @fesetround(i32 0)
  %back = call i32 @llvm.get.rounding()
  %shifted = shl i32 %back, 8
  %both = or i32 %r, %shifted
  ret i32 %both
}
