; Vectors of up to 16 bytes as arguments and return values: SysV's SSE
; class, one XMM register each (Bullet, Olden/health, partialsums).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define <2 x double> @pair(double %a, double %b) {
  %x = insertelement <2 x double> poison, double %a, i64 0
  %y = insertelement <2 x double> %x, double %b, i64 1
  ret <2 x double> %y
}
define double @sum(ptr %p) {
  %v = call <2 x double> @pair(double 1.0, double 2.0)
  %a = extractelement <2 x double> %v, i64 0
  %b = extractelement <2 x double> %v, i64 1
  %s = fadd double %a, %b
  ret double %s
}
define <2 x float> @fpair(float %a, float %b) {
  %x = insertelement <2 x float> poison, float %a, i64 0
  %y = insertelement <2 x float> %x, float %b, i64 1
  ret <2 x float> %y
}
define double @takes(<2 x double> %v) {
  %a = extractelement <2 x double> %v, i64 1
  ret double %a
}
