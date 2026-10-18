; Execute scalar/packed positive and negative FMA reties with a live factor.
; Integer and half-integer inputs keep every expected result exact.
target triple = "x86_64-unknown-linux-gnu"
@scalar64 = private constant double 5.0
@scalar32 = private constant float 5.0
@packed64 = private constant <4 x double> <double 5.0, double 6.0, double -7.0, double 8.0>, align 32
@packed32 = private constant <8 x float> <float 5.0, float 6.0, float -7.0, float 8.0, float 9.0, float -10.0, float 11.0, float 12.0>, align 32

@a64 = private constant <4 x double> <double 2.0, double 4.0, double -2.0, double -4.0>, align 32
@c64 = private constant <4 x double> <double 3.0, double 7.0, double -3.0, double 0.0>, align 32
@a32 = private constant <8 x float> <float 2.0, float 4.0, float -2.0, float -4.0, float 0.5, float 1.0, float -1.0, float -0.5>, align 32
@c32 = private constant <8 x float> <float 3.0, float 7.0, float -3.0, float 0.0, float 1.0, float 2.0, float -3.0, float 4.0>, align 32
@out64 = internal global <4 x double> zeroinitializer, align 32
@out32 = internal global <8 x float> zeroinitializer, align 32

declare double @llvm.fmuladd.f64(double, double, double)
declare float @llvm.fmuladd.f32(float, float, float)
declare <4 x double> @llvm.fmuladd.v4f64(<4 x double>, <4 x double>, <4 x double>)
declare <8 x float> @llvm.fmuladd.v8f32(<8 x float>, <8 x float>, <8 x float>)

define double @scalar(double %a, double %c, ptr %p) #0 {
  %b = load double, ptr %p, align 8
  %f = call double @llvm.fmuladd.f64(double %a, double %b, double %c)
  %out = fadd double %f, %a
  ret double %out
}

define float @negative(float %a, float %c, ptr %p) #0 {
  %b = load float, ptr %p, align 4
  %neg = fneg float %a
  %f = call float @llvm.fmuladd.f32(float %neg, float %b, float %c)
  %out = fadd float %f, %a
  ret float %out
}

define double @both_live(double %a, double %c, ptr %p) #0 {
  %b = load double, ptr %p, align 8
  %f = call double @llvm.fmuladd.f64(double %a, double %b, double %c)
  %keep = fadd double %a, %c
  %out = fadd double %f, %keep
  ret double %out
}

define void @vector(ptr %pa, ptr %pc, ptr %p, ptr %dest) #0 {
  %a = load volatile <4 x double>, ptr %pa, align 32
  %c = load volatile <4 x double>, ptr %pc, align 32
  %b = load <4 x double>, ptr %p, align 32
  %f = call <4 x double> @llvm.fmuladd.v4f64(<4 x double> %a, <4 x double> %b, <4 x double> %c)
  %out = fadd <4 x double> %f, %a
  store <4 x double> %out, ptr %dest, align 32
  ret void
}

define void @vector_negative(ptr %pa, ptr %pc, ptr %p, ptr %dest) #0 {
  %a = load volatile <8 x float>, ptr %pa, align 32
  %c = load volatile <8 x float>, ptr %pc, align 32
  %b = load <8 x float>, ptr %p, align 32
  %neg = fneg <8 x float> %a
  %f = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %neg, <8 x float> %b, <8 x float> %c)
  %out = fadd <8 x float> %f, %a
  store <8 x float> %out, ptr %dest, align 32
  ret void
}

define i32 @main() #0 {
  %s = call double @scalar(double 2.0, double 3.0, ptr @scalar64)
  %s.ok = fcmp oeq double %s, 15.0
  %n = call float @negative(float 2.0, float 3.0, ptr @scalar32)
  %n.ok = fcmp oeq float %n, -5.0
  %both = call double @both_live(double 2.0, double 3.0, ptr @scalar64)
  %both.ok = fcmp oeq double %both, 18.0
  call void @vector(ptr @a64, ptr @c64, ptr @packed64, ptr @out64)
  %v = load <4 x double>, ptr @out64, align 32
  %v.ok = fcmp oeq <4 x double> %v, <double 15.0, double 35.0, double 9.0, double -36.0>
  %v.bits = bitcast <4 x i1> %v.ok to i4
  %v.all = icmp eq i4 %v.bits, -1
  call void @vector_negative(ptr @a32, ptr @c32, ptr @packed32, ptr @out32)
  %vn = load <8 x float>, ptr @out32, align 32
  %vn.ok = fcmp oeq <8 x float> %vn, <float -5.0, float -13.0, float -19.0, float 28.0, float -3.0, float 13.0, float 7.0, float 9.5>
  %vn.bits = bitcast <8 x i1> %vn.ok to i8
  %vn.all = icmp eq i8 %vn.bits, -1
  %a = and i1 %s.ok, %n.ok
  %b = and i1 %a, %both.ok
  %c = and i1 %b, %v.all
  %d = and i1 %c, %vn.all
  %status = select i1 %d, i32 0, i32 1
  ret i32 %status
}
attributes #0 = { "target-cpu"="haswell" }
