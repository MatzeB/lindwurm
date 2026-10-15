; A target intrinsic on a vector type that is not legal: no rule takes it
; apart (cg.target_intrinsics.t).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @llvm.x86.avx2.pmovmskb(<32 x i8>)

; Without AVX2, a 256-bit byte vector splits, which the intrinsic cannot
; take.
define i32 @wide_signs(ptr %a) #0 {
  %x = load <32 x i8>, ptr %a, align 1
  %m = call i32 @llvm.x86.avx2.pmovmskb(<32 x i8> %x)
  ret i32 %m
}

attributes #0 = { "target-cpu"="x86-64" }
