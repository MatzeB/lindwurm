; extractelement and insertelement at a variable index go through a stack
; slot, the index clamped to the lanes (doc/vector_legalization.md, step 4).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @llvm.experimental.cttz.elts.i64.v4i1(<4 x i1>, i1)

; A legal vector: one store, the lane loaded at the index.
define i32 @extract_v4i32(ptr %p, i64 %i) {
  %v = load <4 x i32>, ptr %p, align 4
  %e = extractelement <4 x i32> %v, i64 %i
  ret i32 %e
}

; A split vector: both pieces stored, an i32 index extended.
define double @extract_v4f64(ptr %p, i32 %i) {
  %v = load <4 x double>, ptr %p, align 8
  %e = extractelement <4 x double> %v, i32 %i
  ret double %e
}

; Three lanes, a type that goes lane by lane: the lanes stored one by one,
; the index clamped by a compare rather than a mask.
define float @extract_v3f32(ptr %p, i64 %i) {
  %v = load <3 x float>, ptr %p, align 4
  %e = extractelement <3 x float> %v, i64 %i
  ret float %e
}

; An insert: the vector stored, the lane over it, the vector loaded back.
define void @insert_v8i16(ptr %p, i16 %x, i32 %i) {
  %v = load <8 x i16>, ptr %p, align 2
  %w = insertelement <8 x i16> %v, i16 %x, i32 %i
  store <8 x i16> %w, ptr %p, align 2
  ret void
}

; TSVC's Searching: the first lane over a limit, then that lane's value.
define double @first_above(ptr %p, double %limit) {
  %v = load <4 x double>, ptr %p, align 8
  %head = insertelement <4 x double> poison, double %limit, i64 0
  %splat = shufflevector <4 x double> %head, <4 x double> poison, <4 x i32> zeroinitializer
  %c = fcmp ogt <4 x double> %v, %splat
  %n = call i64 @llvm.experimental.cttz.elts.i64.v4i1(<4 x i1> %c, i1 false)
  %e = extractelement <4 x double> %v, i64 %n
  ret double %e
}
