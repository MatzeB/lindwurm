; A mask made by truncating a 256-bit vector stays <32 x i1> where the
; cttz.elts expansion reads it lane by lane: the cast to it has no YMM form
; to ask about (7zip's ShrinkDecoder).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @llvm.experimental.cttz.elts.i64.v32i1(<32 x i1>, i1)

define i64 @first_clear(ptr %p) #0 {
  %v = load <32 x i8>, ptr %p, align 1
  %m = trunc <32 x i8> %v to <32 x i1>
  %n = xor <32 x i1> %m, splat (i1 true)
  %r = call i64 @llvm.experimental.cttz.elts.i64.v32i1(<32 x i1> %n, i1 true)
  ret i64 %r
}

attributes #0 = { "target-cpu"="haswell" }
