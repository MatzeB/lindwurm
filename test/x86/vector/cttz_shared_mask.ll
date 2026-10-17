; A cold first-set-lane reader must not scalarize a shared hot any-bit test.
; The cttz-only case still benefits from scalar compares and selects.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i64 @llvm.experimental.cttz.elts.i64.v8i1(<8 x i1>, i1)

define i64 @mixed_f32(ptr %p) #0 {
  %v = load <8 x float>, ptr %p, align 4
  %mask = fcmp ogt <8 x float> %v, zeroinitializer
  %bits = bitcast <8 x i1> %mask to i8
  %any = icmp ne i8 %bits, 0
  br i1 %any, label %found, label %absent
found:
  %first = call i64 @llvm.experimental.cttz.elts.i64.v8i1(<8 x i1> %mask, i1 false)
  ret i64 %first
absent:
  ret i64 8
}

define i64 @mixed_f64(ptr %p) #0 {
  %v = load <8 x double>, ptr %p, align 8
  %mask = fcmp ogt <8 x double> %v, zeroinitializer
  %bits = bitcast <8 x i1> %mask to i8
  %any = icmp ne i8 %bits, 0
  br i1 %any, label %found, label %absent
found:
  %first = call i64 @llvm.experimental.cttz.elts.i64.v8i1(<8 x i1> %mask, i1 false)
  ret i64 %first
absent:
  ret i64 8
}

define i64 @lane_only(ptr %p) #0 {
  %v = load <8 x float>, ptr %p, align 4
  %mask = fcmp ogt <8 x float> %v, zeroinitializer
  %first = call i64 @llvm.experimental.cttz.elts.i64.v8i1(<8 x i1> %mask, i1 false)
  ret i64 %first
}

attributes #0 = { "target-cpu"="haswell" }
