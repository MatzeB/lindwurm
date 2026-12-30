target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; A fixed-point product, which the x86 backend does not compile: a
; refusal that names the function, as AArch64 gives one.
declare i32 @llvm.smul.fix.i32(i32, i32, i32)

define i32 @scaled_product(i32 %a, i32 %b) {
  %r = call i32 @llvm.smul.fix.i32(i32 %a, i32 %b, i32 4)
  ret i32 %r
}
