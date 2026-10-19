; frem calls libm's fmod, or fmodf for a float, on the ARBITRARY state like
; LLVM's libcall from the entry chain; a vector one calls it lane by lane.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define double @frem_f64(double %x, double %y) {
  %r = frem double %x, %y
  ret double %r
}

define float @frem_f32(float %x, float %y) {
  %r = frem float %x, %y
  ret float %r
}

; The remainder is used after the call, which is then no tail call.
define double @frem_f64_scaled(double %x, double %y) {
  %r = frem double %x, %y
  %s = fmul double %r, 2.0
  ret double %s
}

define void @frem_v2f64(ptr %out, <2 x double> %x, <2 x double> %y) {
  %r = frem <2 x double> %x, %y
  store <2 x double> %r, ptr %out, align 16
  ret void
}

define void @frem_v4f32(ptr %out, <4 x float> %x, <4 x float> %y) {
  %r = frem <4 x float> %x, %y
  store <4 x float> %r, ptr %out, align 16
  ret void
}
