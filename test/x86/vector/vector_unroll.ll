; Operations that vector legalization unrolls without the rest of their
; graph (doc/vector_legalization.md, step 2).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr>, i32, <4 x i1>, <4 x i32>)
declare i1 @llvm.vector.reduce.or.v4i1(<4 x i1>)
declare <4 x float> @llvm.sin.v4f32(<4 x float>)

; make_dparser's shape: the mask of a compare is tested with movmsk, which
; stays packed, while the gather that feeds the compare goes lane by lane.
define i32 @gather_any(ptr %pointers) {
  %p = load <4 x ptr>, ptr %pointers, align 8
  %g = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %p, i32 4, <4 x i1> splat (i1 true), <4 x i32> poison)
  %c = icmp sgt <4 x i32> %g, zeroinitializer
  %any = call i1 @llvm.vector.reduce.or.v4i1(<4 x i1> %c)
  %r = zext i1 %any to i32
  ret i32 %r
}

; A division by a variable goes lane by lane; the add between it and the
; store follows, as converting its lanes would cost more.
define void @divide_add(ptr %a, ptr %b, ptr %c, ptr %out) {
  %x = load <4 x i32>, ptr %a, align 4
  %y = load <4 x i32>, ptr %b, align 4
  %z = load <4 x i32>, ptr %c, align 4
  %q = udiv <4 x i32> %x, %y
  %s = add <4 x i32> %q, %z
  store <4 x i32> %s, ptr %out, align 4
  ret void
}

; Packed float arithmetic around a sine of each lane: the multiplies and
; adds of the longer packed chain stay packed.
define void @sine(ptr %a, ptr %b, ptr %out) {
  %x = load <4 x float>, ptr %a, align 4
  %y = load <4 x float>, ptr %b, align 4
  %m = fmul <4 x float> %x, %y
  %n = fadd <4 x float> %m, %x
  %o = fmul <4 x float> %n, %y
  %s = call <4 x float> @llvm.sin.v4f32(<4 x float> %o)
  %t = fadd <4 x float> %s, %x
  %u = fmul <4 x float> %t, %y
  %v = fadd <4 x float> %u, %m
  %w = fmul <4 x float> %v, %n
  store <4 x float> %w, ptr %out, align 4
  ret void
}
