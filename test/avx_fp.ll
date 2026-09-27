target triple = "x86_64-unknown-linux-gnu"

declare float @llvm.sqrt.f32(float)
declare double @llvm.sqrt.f64(double)
declare double @llvm.fmuladd.f64(double, double, double)

define float @arithmetic_ss(float %x, float %y) #0 {
  %p = fmul float %x, %y
  %s = fadd float %x, %y
  %d = fsub float %s, %y
  %r = fdiv float %p, %d
  ret float %r
}
define float @sqrt_ss(float %x) #0 {
  %r = call float @llvm.sqrt.f32(float %x)
  ret float %r
}
define float @memory_ss(ptr %p, float %x) #0 {
  %v = load float, ptr %p, align 1
  %r = fadd float %x, %v
  store float %r, ptr %p, align 1
  ret float %r
}
define i1 @compare_ss(ptr %p, float %x) #0 {
  %v = load float, ptr %p, align 1
  %r = fcmp olt float %x, %v
  ret i1 %r
}
define float @convert_i32_ss(i32 %x) #0 {
  %r = sitofp i32 %x to float
  ret float %r
}
define i32 @convert_ss_i32(float %x) #0 {
  %r = fptosi float %x to i32
  ret i32 %r
}
define float @convert_i64_ss(i64 %x) #0 {
  %r = sitofp i64 %x to float
  ret float %r
}
define i64 @convert_ss_i64(float %x) #0 {
  %r = fptosi float %x to i64
  ret i64 %r
}
define double @arithmetic_sd(double %x, double %y) #0 {
  %p = fmul double %x, %y
  %s = fadd double %x, %y
  %d = fsub double %s, %y
  %r = fdiv double %p, %d
  ret double %r
}
define double @sqrt_sd(double %x) #0 {
  %r = call double @llvm.sqrt.f64(double %x)
  ret double %r
}
define double @memory_sd(ptr %p, double %x) #0 {
  %v = load double, ptr %p, align 1
  %r = fadd double %x, %v
  store double %r, ptr %p, align 1
  ret double %r
}
define i1 @compare_sd(ptr %p, double %x) #0 {
  %v = load double, ptr %p, align 1
  %r = fcmp olt double %x, %v
  ret i1 %r
}
define double @convert_i32_sd(i32 %x) #0 {
  %r = sitofp i32 %x to double
  ret double %r
}
define i32 @convert_sd_i32(double %x) #0 {
  %r = fptosi double %x to i32
  ret i32 %r
}
define double @convert_i64_sd(i64 %x) #0 {
  %r = sitofp i64 %x to double
  ret double %r
}
define i64 @convert_sd_i64(double %x) #0 {
  %r = fptosi double %x to i64
  ret i64 %r
}
define double @extend(float %x) #0 {
  %r = fpext float %x to double
  ret double %r
}
define float @truncate(double %x) #0 {
  %r = fptrunc double %x to float
  ret float %r
}
define i64 @negate_bits(i64 %x) #0 {
  %f = bitcast i64 %x to double
  %n = fneg double %f
  %r = bitcast double %n to i64
  ret i64 %r
}
define double @legacy(double %x, double %y) #1 {
  %p = fmul double %x, %y
  %s = fadd double %x, %y
  %r = fsub double %p, %s
  ret double %r
}
define double @fma_cpu(double %x, double %y, double %z) #2 {
  %r = call double @llvm.fmuladd.f64(double %x, double %y, double %z)
  ret double %r
}
define double @fma_disabled(double %x, double %y, double %z) #3 {
  %r = call double @llvm.fmuladd.f64(double %x, double %y, double %z)
  ret double %r
}

; The callee clobbers argument registers; the caller must spill a full XMM.
define double @across_call(double %x, double %y) #0 {
  %p = fmul double %x, %y
  %v = call double @arithmetic_sd(double %x, double %y)
  %r = fadd double %p, %v
  ret double %r
}

define i32 @main() #0 {
  %v0 = call float @arithmetic_ss(float 6.0, float 2.0)
  %ok0 = fcmp oeq float %v0, 2.0
  %v1 = call float @sqrt_ss(float 9.0)
  %ok1 = fcmp oeq float %v1, 3.0
  %all1 = and i1 %ok0, %ok1
  %v2 = call float @convert_i32_ss(i32 -123)
  %ok2 = fcmp oeq float %v2, -123.0
  %all2 = and i1 %all1, %ok2
  %v3 = call i32 @convert_ss_i32(float -123.75)
  %ok3 = icmp eq i32 %v3, -123
  %all3 = and i1 %all2, %ok3
  %v4 = call float @convert_i64_ss(i64 -123)
  %ok4 = fcmp oeq float %v4, -123.0
  %all4 = and i1 %all3, %ok4
  %v5 = call i64 @convert_ss_i64(float -123.75)
  %ok5 = icmp eq i64 %v5, -123
  %all5 = and i1 %all4, %ok5
  %v6 = call double @arithmetic_sd(double 6.0, double 2.0)
  %ok6 = fcmp oeq double %v6, 2.0
  %all6 = and i1 %all5, %ok6
  %v7 = call double @sqrt_sd(double 9.0)
  %ok7 = fcmp oeq double %v7, 3.0
  %all7 = and i1 %all6, %ok7
  %v8 = call double @convert_i32_sd(i32 -123)
  %ok8 = fcmp oeq double %v8, -123.0
  %all8 = and i1 %all7, %ok8
  %v9 = call i32 @convert_sd_i32(double -123.75)
  %ok9 = icmp eq i32 %v9, -123
  %all9 = and i1 %all8, %ok9
  %v10 = call double @convert_i64_sd(i64 -123)
  %ok10 = fcmp oeq double %v10, -123.0
  %all10 = and i1 %all9, %ok10
  %v11 = call i64 @convert_sd_i64(double -123.75)
  %ok11 = icmp eq i64 %v11, -123
  %all11 = and i1 %all10, %ok11
  %v12 = call double @extend(float -2.5)
  %ok12 = fcmp oeq double %v12, -2.5
  %all12 = and i1 %all11, %ok12
  %v13 = call float @truncate(double -2.5)
  %ok13 = fcmp oeq float %v13, -2.5
  %all13 = and i1 %all12, %ok13
  %v14 = call i64 @negate_bits(i64 0)
  %ok14 = icmp eq i64 %v14, -9223372036854775808
  %all14 = and i1 %all13, %ok14
  %v15 = call i64 @negate_bits(i64 9221120237041090626)
  %ok15 = icmp eq i64 %v15, -2251799813685182
  %all15 = and i1 %all14, %ok15
  %v16 = call double @legacy(double 6.0, double 2.0)
  %ok16 = fcmp oeq double %v16, 4.0
  %all16 = and i1 %all15, %ok16
  %v17 = call double @across_call(double 6.0, double 2.0)
  %ok17 = fcmp oeq double %v17, 14.0
  %all17 = and i1 %all16, %ok17
  %fp = alloca float, align 8
  store float 2.0, ptr %fp
  %fr = call float @memory_ss(ptr %fp, float 1.0)
  %fv = load float, ptr %fp
  %fok = fcmp oeq float %fr, 3.0
  %fstored = fcmp oeq float %fv, 3.0
  %fc = call i1 @compare_ss(ptr %fp, float 2.0)
  %fgood = and i1 %fok, %fstored
  %fcond = and i1 %fgood, %fc
  %fall = and i1 %all17, %fcond
  %dp = alloca double, align 8
  store double 2.0, ptr %dp
  %dr = call double @memory_sd(ptr %dp, double 1.0)
  %dv = load double, ptr %dp
  %dok = fcmp oeq double %dr, 3.0
  %dstored = fcmp oeq double %dv, 3.0
  %dc = call i1 @compare_sd(ptr %dp, double 2.0)
  %dgood = and i1 %dok, %dstored
  %dcond = and i1 %dgood, %dc
  %dall = and i1 %fall, %dcond
  %bad = xor i1 %dall, true
  %exit = zext i1 %bad to i32
  ret i32 %exit
}

attributes #0 = { "target-features"="+avx,-fma" }
attributes #1 = { "target-features"="+sse2,-avx" }
attributes #2 = { "target-cpu"="haswell" }
attributes #3 = { "target-cpu"="haswell" "target-features"="-avx" }
