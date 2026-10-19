; Calls joined by `or` and `shl` the way the 128-bit movmsk chunks of a
; mask's bits are (`join_movmsk_pairs()` in x86/isel/vector_legalize.py),
; but of other intrinsics with two arguments and one, which the join must
; leave alone (PAQ8p stopped on the first).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i32 @two_arguments(i32 %a, i32 %b, i32 %c, i32 %d) #0 {
  %x = call i32 @llvm.smax.i32(i32 %a, i32 %b)
  %y = call i32 @llvm.umin.i32(i32 %c, i32 %d)
  %s = shl i32 %y, 4
  %o = or i32 %x, %s
  ret i32 %o
}

define i32 @one_argument(i32 %a, i32 %c) #0 {
  %x = call i32 @llvm.ctpop.i32(i32 %a)
  %y = call i32 @llvm.ctpop.i32(i32 %c)
  %s = shl i32 %y, 4
  %o = or i32 %x, %s
  ret i32 %o
}

declare i32 @llvm.smax.i32(i32, i32)
declare i32 @llvm.umin.i32(i32, i32)
declare i32 @llvm.ctpop.i32(i32)

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
