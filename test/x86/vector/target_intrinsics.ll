; Target intrinsics stay as they are next to operations that go lane by
; lane, and only take legal types (doc/vector_legalization.md, step 3).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @llvm.x86.sse2.pmovmskb.128(<16 x i8>)

; The sign bits of a quotient by a variable divisor: the division goes lane
; by lane, the movmsk reads the quotient put together.
define i32 @quotient_signs(ptr %a, ptr %b) #0 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %q = sdiv <16 x i8> %x, %y
  %m = call i32 @llvm.x86.sse2.pmovmskb.128(<16 x i8> %q)
  ret i32 %m
}

attributes #0 = { "target-cpu"="x86-64" }
