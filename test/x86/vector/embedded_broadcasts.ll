; A scalar read repeated in every lane and read once, by packed
; floating-point arithmetic, a multiply-add in each of its operands or
; integer arithmetic, logic, minimum, maximum and compares: with
; AVX-512 (and VL below 512 bits) the reader takes it from memory as an
; embedded broadcast, commuted where it commutes; a subtraction from
; it, a shared or volatile read and a hoisted one keep their register.
; The vectors are read volatile, which keeps them in registers: an
; instruction has one memory operand, and a vector read folded there
; at selection leaves the broadcast its register, at no cost.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define void @fadd_float4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x float>, ptr %xp, align 1
  %y = load volatile <4 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %s, i64 0
  %b = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  %r = fadd <4 x float> %x, %b
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @fsub_float4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x float>, ptr %xp, align 1
  %y = load volatile <4 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %s, i64 0
  %b = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  %r = fsub <4 x float> %x, %b
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @rsub_float4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x float>, ptr %xp, align 1
  %y = load volatile <4 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %s, i64 0
  %b = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  %r = fsub <4 x float> %b, %x
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @fmul_float4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x float>, ptr %xp, align 1
  %y = load volatile <4 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %s, i64 0
  %b = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  %r = fmul <4 x float> %b, %x
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @fdiv_float4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x float>, ptr %xp, align 1
  %y = load volatile <4 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %s, i64 0
  %b = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  %r = fdiv <4 x float> %x, %b
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @min_float4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x float>, ptr %xp, align 1
  %y = load volatile <4 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %s, i64 0
  %b = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  %c = fcmp olt <4 x float> %x, %b
  %r = select <4 x i1> %c, <4 x float> %x, <4 x float> %b
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @max_float4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x float>, ptr %xp, align 1
  %y = load volatile <4 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %s, i64 0
  %b = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  %c = fcmp ogt <4 x float> %x, %b
  %r = select <4 x i1> %c, <4 x float> %x, <4 x float> %b
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @fma_factor_float4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x float>, ptr %xp, align 1
  %y = load volatile <4 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %s, i64 0
  %b = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  %r = call <4 x float> @llvm.fma.v4f32(<4 x float> %x, <4 x float> %b, <4 x float> %y)
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @fma_first_float4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x float>, ptr %xp, align 1
  %y = load volatile <4 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %s, i64 0
  %b = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  %r = call <4 x float> @llvm.fma.v4f32(<4 x float> %b, <4 x float> %x, <4 x float> %y)
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @fma_addend_float4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x float>, ptr %xp, align 1
  %y = load volatile <4 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %s, i64 0
  %b = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  %r = call <4 x float> @llvm.fma.v4f32(<4 x float> %x, <4 x float> %y, <4 x float> %b)
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @fms_float4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x float>, ptr %xp, align 1
  %y = load volatile <4 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %s, i64 0
  %b = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  %nb = fneg <4 x float> %b
  %r = call <4 x float> @llvm.fma.v4f32(<4 x float> %x, <4 x float> %y, <4 x float> %nb)
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @fadd_float8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x float>, ptr %xp, align 1
  %y = load volatile <8 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <8 x float> poison, float %s, i64 0
  %b = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  %r = fadd <8 x float> %x, %b
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @fsub_float8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x float>, ptr %xp, align 1
  %y = load volatile <8 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <8 x float> poison, float %s, i64 0
  %b = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  %r = fsub <8 x float> %x, %b
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @rsub_float8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x float>, ptr %xp, align 1
  %y = load volatile <8 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <8 x float> poison, float %s, i64 0
  %b = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  %r = fsub <8 x float> %b, %x
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @fmul_float8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x float>, ptr %xp, align 1
  %y = load volatile <8 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <8 x float> poison, float %s, i64 0
  %b = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  %r = fmul <8 x float> %b, %x
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @fdiv_float8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x float>, ptr %xp, align 1
  %y = load volatile <8 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <8 x float> poison, float %s, i64 0
  %b = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  %r = fdiv <8 x float> %x, %b
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @min_float8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x float>, ptr %xp, align 1
  %y = load volatile <8 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <8 x float> poison, float %s, i64 0
  %b = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  %c = fcmp olt <8 x float> %x, %b
  %r = select <8 x i1> %c, <8 x float> %x, <8 x float> %b
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @max_float8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x float>, ptr %xp, align 1
  %y = load volatile <8 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <8 x float> poison, float %s, i64 0
  %b = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  %c = fcmp ogt <8 x float> %x, %b
  %r = select <8 x i1> %c, <8 x float> %x, <8 x float> %b
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @fma_factor_float8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x float>, ptr %xp, align 1
  %y = load volatile <8 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <8 x float> poison, float %s, i64 0
  %b = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  %r = call <8 x float> @llvm.fma.v8f32(<8 x float> %x, <8 x float> %b, <8 x float> %y)
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @fma_first_float8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x float>, ptr %xp, align 1
  %y = load volatile <8 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <8 x float> poison, float %s, i64 0
  %b = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  %r = call <8 x float> @llvm.fma.v8f32(<8 x float> %b, <8 x float> %x, <8 x float> %y)
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @fma_addend_float8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x float>, ptr %xp, align 1
  %y = load volatile <8 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <8 x float> poison, float %s, i64 0
  %b = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  %r = call <8 x float> @llvm.fma.v8f32(<8 x float> %x, <8 x float> %y, <8 x float> %b)
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @fms_float8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x float>, ptr %xp, align 1
  %y = load volatile <8 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <8 x float> poison, float %s, i64 0
  %b = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  %nb = fneg <8 x float> %b
  %r = call <8 x float> @llvm.fma.v8f32(<8 x float> %x, <8 x float> %y, <8 x float> %nb)
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @fadd_float16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x float>, ptr %xp, align 1
  %y = load volatile <16 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <16 x float> poison, float %s, i64 0
  %b = shufflevector <16 x float> %i, <16 x float> poison, <16 x i32> zeroinitializer
  %r = fadd <16 x float> %x, %b
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @fsub_float16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x float>, ptr %xp, align 1
  %y = load volatile <16 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <16 x float> poison, float %s, i64 0
  %b = shufflevector <16 x float> %i, <16 x float> poison, <16 x i32> zeroinitializer
  %r = fsub <16 x float> %x, %b
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @rsub_float16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x float>, ptr %xp, align 1
  %y = load volatile <16 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <16 x float> poison, float %s, i64 0
  %b = shufflevector <16 x float> %i, <16 x float> poison, <16 x i32> zeroinitializer
  %r = fsub <16 x float> %b, %x
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @fmul_float16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x float>, ptr %xp, align 1
  %y = load volatile <16 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <16 x float> poison, float %s, i64 0
  %b = shufflevector <16 x float> %i, <16 x float> poison, <16 x i32> zeroinitializer
  %r = fmul <16 x float> %b, %x
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @fdiv_float16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x float>, ptr %xp, align 1
  %y = load volatile <16 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <16 x float> poison, float %s, i64 0
  %b = shufflevector <16 x float> %i, <16 x float> poison, <16 x i32> zeroinitializer
  %r = fdiv <16 x float> %x, %b
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @min_float16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x float>, ptr %xp, align 1
  %y = load volatile <16 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <16 x float> poison, float %s, i64 0
  %b = shufflevector <16 x float> %i, <16 x float> poison, <16 x i32> zeroinitializer
  %c = fcmp olt <16 x float> %x, %b
  %r = select <16 x i1> %c, <16 x float> %x, <16 x float> %b
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @max_float16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x float>, ptr %xp, align 1
  %y = load volatile <16 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <16 x float> poison, float %s, i64 0
  %b = shufflevector <16 x float> %i, <16 x float> poison, <16 x i32> zeroinitializer
  %c = fcmp ogt <16 x float> %x, %b
  %r = select <16 x i1> %c, <16 x float> %x, <16 x float> %b
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @fma_factor_float16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x float>, ptr %xp, align 1
  %y = load volatile <16 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <16 x float> poison, float %s, i64 0
  %b = shufflevector <16 x float> %i, <16 x float> poison, <16 x i32> zeroinitializer
  %r = call <16 x float> @llvm.fma.v16f32(<16 x float> %x, <16 x float> %b, <16 x float> %y)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @fma_first_float16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x float>, ptr %xp, align 1
  %y = load volatile <16 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <16 x float> poison, float %s, i64 0
  %b = shufflevector <16 x float> %i, <16 x float> poison, <16 x i32> zeroinitializer
  %r = call <16 x float> @llvm.fma.v16f32(<16 x float> %b, <16 x float> %x, <16 x float> %y)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @fma_addend_float16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x float>, ptr %xp, align 1
  %y = load volatile <16 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <16 x float> poison, float %s, i64 0
  %b = shufflevector <16 x float> %i, <16 x float> poison, <16 x i32> zeroinitializer
  %r = call <16 x float> @llvm.fma.v16f32(<16 x float> %x, <16 x float> %y, <16 x float> %b)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @fms_float16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x float>, ptr %xp, align 1
  %y = load volatile <16 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <16 x float> poison, float %s, i64 0
  %b = shufflevector <16 x float> %i, <16 x float> poison, <16 x i32> zeroinitializer
  %nb = fneg <16 x float> %b
  %r = call <16 x float> @llvm.fma.v16f32(<16 x float> %x, <16 x float> %y, <16 x float> %nb)
  store <16 x float> %r, ptr %out, align 1
  ret void
}

define void @fadd_double2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x double>, ptr %xp, align 1
  %y = load volatile <2 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <2 x double> poison, double %s, i64 0
  %b = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  %r = fadd <2 x double> %x, %b
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @fsub_double2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x double>, ptr %xp, align 1
  %y = load volatile <2 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <2 x double> poison, double %s, i64 0
  %b = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  %r = fsub <2 x double> %x, %b
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @rsub_double2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x double>, ptr %xp, align 1
  %y = load volatile <2 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <2 x double> poison, double %s, i64 0
  %b = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  %r = fsub <2 x double> %b, %x
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @fmul_double2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x double>, ptr %xp, align 1
  %y = load volatile <2 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <2 x double> poison, double %s, i64 0
  %b = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  %r = fmul <2 x double> %b, %x
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @fdiv_double2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x double>, ptr %xp, align 1
  %y = load volatile <2 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <2 x double> poison, double %s, i64 0
  %b = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  %r = fdiv <2 x double> %x, %b
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @min_double2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x double>, ptr %xp, align 1
  %y = load volatile <2 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <2 x double> poison, double %s, i64 0
  %b = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  %c = fcmp olt <2 x double> %x, %b
  %r = select <2 x i1> %c, <2 x double> %x, <2 x double> %b
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @max_double2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x double>, ptr %xp, align 1
  %y = load volatile <2 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <2 x double> poison, double %s, i64 0
  %b = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  %c = fcmp ogt <2 x double> %x, %b
  %r = select <2 x i1> %c, <2 x double> %x, <2 x double> %b
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @fma_factor_double2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x double>, ptr %xp, align 1
  %y = load volatile <2 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <2 x double> poison, double %s, i64 0
  %b = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  %r = call <2 x double> @llvm.fma.v2f64(<2 x double> %x, <2 x double> %b, <2 x double> %y)
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @fma_first_double2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x double>, ptr %xp, align 1
  %y = load volatile <2 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <2 x double> poison, double %s, i64 0
  %b = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  %r = call <2 x double> @llvm.fma.v2f64(<2 x double> %b, <2 x double> %x, <2 x double> %y)
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @fma_addend_double2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x double>, ptr %xp, align 1
  %y = load volatile <2 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <2 x double> poison, double %s, i64 0
  %b = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  %r = call <2 x double> @llvm.fma.v2f64(<2 x double> %x, <2 x double> %y, <2 x double> %b)
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @fms_double2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x double>, ptr %xp, align 1
  %y = load volatile <2 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <2 x double> poison, double %s, i64 0
  %b = shufflevector <2 x double> %i, <2 x double> poison, <2 x i32> zeroinitializer
  %nb = fneg <2 x double> %b
  %r = call <2 x double> @llvm.fma.v2f64(<2 x double> %x, <2 x double> %y, <2 x double> %nb)
  store <2 x double> %r, ptr %out, align 1
  ret void
}

define void @fadd_double4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x double>, ptr %xp, align 1
  %y = load volatile <4 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <4 x double> poison, double %s, i64 0
  %b = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  %r = fadd <4 x double> %x, %b
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @fsub_double4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x double>, ptr %xp, align 1
  %y = load volatile <4 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <4 x double> poison, double %s, i64 0
  %b = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  %r = fsub <4 x double> %x, %b
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @rsub_double4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x double>, ptr %xp, align 1
  %y = load volatile <4 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <4 x double> poison, double %s, i64 0
  %b = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  %r = fsub <4 x double> %b, %x
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @fmul_double4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x double>, ptr %xp, align 1
  %y = load volatile <4 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <4 x double> poison, double %s, i64 0
  %b = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  %r = fmul <4 x double> %b, %x
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @fdiv_double4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x double>, ptr %xp, align 1
  %y = load volatile <4 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <4 x double> poison, double %s, i64 0
  %b = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  %r = fdiv <4 x double> %x, %b
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @min_double4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x double>, ptr %xp, align 1
  %y = load volatile <4 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <4 x double> poison, double %s, i64 0
  %b = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  %c = fcmp olt <4 x double> %x, %b
  %r = select <4 x i1> %c, <4 x double> %x, <4 x double> %b
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @max_double4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x double>, ptr %xp, align 1
  %y = load volatile <4 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <4 x double> poison, double %s, i64 0
  %b = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  %c = fcmp ogt <4 x double> %x, %b
  %r = select <4 x i1> %c, <4 x double> %x, <4 x double> %b
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @fma_factor_double4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x double>, ptr %xp, align 1
  %y = load volatile <4 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <4 x double> poison, double %s, i64 0
  %b = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  %r = call <4 x double> @llvm.fma.v4f64(<4 x double> %x, <4 x double> %b, <4 x double> %y)
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @fma_first_double4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x double>, ptr %xp, align 1
  %y = load volatile <4 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <4 x double> poison, double %s, i64 0
  %b = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  %r = call <4 x double> @llvm.fma.v4f64(<4 x double> %b, <4 x double> %x, <4 x double> %y)
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @fma_addend_double4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x double>, ptr %xp, align 1
  %y = load volatile <4 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <4 x double> poison, double %s, i64 0
  %b = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  %r = call <4 x double> @llvm.fma.v4f64(<4 x double> %x, <4 x double> %y, <4 x double> %b)
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @fms_double4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x double>, ptr %xp, align 1
  %y = load volatile <4 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <4 x double> poison, double %s, i64 0
  %b = shufflevector <4 x double> %i, <4 x double> poison, <4 x i32> zeroinitializer
  %nb = fneg <4 x double> %b
  %r = call <4 x double> @llvm.fma.v4f64(<4 x double> %x, <4 x double> %y, <4 x double> %nb)
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @fadd_double8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x double>, ptr %xp, align 1
  %y = load volatile <8 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <8 x double> poison, double %s, i64 0
  %b = shufflevector <8 x double> %i, <8 x double> poison, <8 x i32> zeroinitializer
  %r = fadd <8 x double> %x, %b
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @fsub_double8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x double>, ptr %xp, align 1
  %y = load volatile <8 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <8 x double> poison, double %s, i64 0
  %b = shufflevector <8 x double> %i, <8 x double> poison, <8 x i32> zeroinitializer
  %r = fsub <8 x double> %x, %b
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @rsub_double8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x double>, ptr %xp, align 1
  %y = load volatile <8 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <8 x double> poison, double %s, i64 0
  %b = shufflevector <8 x double> %i, <8 x double> poison, <8 x i32> zeroinitializer
  %r = fsub <8 x double> %b, %x
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @fmul_double8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x double>, ptr %xp, align 1
  %y = load volatile <8 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <8 x double> poison, double %s, i64 0
  %b = shufflevector <8 x double> %i, <8 x double> poison, <8 x i32> zeroinitializer
  %r = fmul <8 x double> %b, %x
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @fdiv_double8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x double>, ptr %xp, align 1
  %y = load volatile <8 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <8 x double> poison, double %s, i64 0
  %b = shufflevector <8 x double> %i, <8 x double> poison, <8 x i32> zeroinitializer
  %r = fdiv <8 x double> %x, %b
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @min_double8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x double>, ptr %xp, align 1
  %y = load volatile <8 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <8 x double> poison, double %s, i64 0
  %b = shufflevector <8 x double> %i, <8 x double> poison, <8 x i32> zeroinitializer
  %c = fcmp olt <8 x double> %x, %b
  %r = select <8 x i1> %c, <8 x double> %x, <8 x double> %b
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @max_double8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x double>, ptr %xp, align 1
  %y = load volatile <8 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <8 x double> poison, double %s, i64 0
  %b = shufflevector <8 x double> %i, <8 x double> poison, <8 x i32> zeroinitializer
  %c = fcmp ogt <8 x double> %x, %b
  %r = select <8 x i1> %c, <8 x double> %x, <8 x double> %b
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @fma_factor_double8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x double>, ptr %xp, align 1
  %y = load volatile <8 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <8 x double> poison, double %s, i64 0
  %b = shufflevector <8 x double> %i, <8 x double> poison, <8 x i32> zeroinitializer
  %r = call <8 x double> @llvm.fma.v8f64(<8 x double> %x, <8 x double> %b, <8 x double> %y)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @fma_first_double8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x double>, ptr %xp, align 1
  %y = load volatile <8 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <8 x double> poison, double %s, i64 0
  %b = shufflevector <8 x double> %i, <8 x double> poison, <8 x i32> zeroinitializer
  %r = call <8 x double> @llvm.fma.v8f64(<8 x double> %b, <8 x double> %x, <8 x double> %y)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @fma_addend_double8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x double>, ptr %xp, align 1
  %y = load volatile <8 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <8 x double> poison, double %s, i64 0
  %b = shufflevector <8 x double> %i, <8 x double> poison, <8 x i32> zeroinitializer
  %r = call <8 x double> @llvm.fma.v8f64(<8 x double> %x, <8 x double> %y, <8 x double> %b)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @fms_double8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x double>, ptr %xp, align 1
  %y = load volatile <8 x double>, ptr %yp, align 1
  %s = load double, ptr %p, align 1
  %i = insertelement <8 x double> poison, double %s, i64 0
  %b = shufflevector <8 x double> %i, <8 x double> poison, <8 x i32> zeroinitializer
  %nb = fneg <8 x double> %b
  %r = call <8 x double> @llvm.fma.v8f64(<8 x double> %x, <8 x double> %y, <8 x double> %nb)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @add_i32x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i32>, ptr %xp, align 1
  %y = load volatile <4 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %s, i64 0
  %b = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %r = add <4 x i32> %x, %b
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @sub_i32x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i32>, ptr %xp, align 1
  %y = load volatile <4 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %s, i64 0
  %b = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %r = sub <4 x i32> %x, %b
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @rsub_i32x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i32>, ptr %xp, align 1
  %y = load volatile <4 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %s, i64 0
  %b = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %r = sub <4 x i32> %b, %x
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @and_i32x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i32>, ptr %xp, align 1
  %y = load volatile <4 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %s, i64 0
  %b = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %r = and <4 x i32> %b, %x
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @or_i32x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i32>, ptr %xp, align 1
  %y = load volatile <4 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %s, i64 0
  %b = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %r = or <4 x i32> %x, %b
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @xor_i32x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i32>, ptr %xp, align 1
  %y = load volatile <4 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %s, i64 0
  %b = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %r = xor <4 x i32> %x, %b
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @mul_i32x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i32>, ptr %xp, align 1
  %y = load volatile <4 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %s, i64 0
  %b = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %r = mul <4 x i32> %x, %b
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @smin_i32x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i32>, ptr %xp, align 1
  %y = load volatile <4 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %s, i64 0
  %b = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %r = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %x, <4 x i32> %b)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @umax_i32x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i32>, ptr %xp, align 1
  %y = load volatile <4 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %s, i64 0
  %b = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %r = call <4 x i32> @llvm.umax.v4i32(<4 x i32> %b, <4 x i32> %x)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @select_gt_i32x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i32>, ptr %xp, align 1
  %y = load volatile <4 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %s, i64 0
  %b = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %c = icmp sgt <4 x i32> %x, %b
  %r = select <4 x i1> %c, <4 x i32> %x, <4 x i32> %y
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @select_eq_i32x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i32>, ptr %xp, align 1
  %y = load volatile <4 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %s, i64 0
  %b = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %c = icmp eq <4 x i32> %b, %x
  %r = select <4 x i1> %c, <4 x i32> %y, <4 x i32> %x
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @select_bgt_i32x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i32>, ptr %xp, align 1
  %y = load volatile <4 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %s, i64 0
  %b = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %c = icmp sgt <4 x i32> %b, %x
  %r = select <4 x i1> %c, <4 x i32> %x, <4 x i32> %y
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @select_ule_i32x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i32>, ptr %xp, align 1
  %y = load volatile <4 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %s, i64 0
  %b = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %c = icmp ule <4 x i32> %b, %x
  %r = select <4 x i1> %c, <4 x i32> %x, <4 x i32> %y
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @add_i32x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i32>, ptr %xp, align 1
  %y = load volatile <8 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %s, i64 0
  %b = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %r = add <8 x i32> %x, %b
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @sub_i32x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i32>, ptr %xp, align 1
  %y = load volatile <8 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %s, i64 0
  %b = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %r = sub <8 x i32> %x, %b
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @rsub_i32x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i32>, ptr %xp, align 1
  %y = load volatile <8 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %s, i64 0
  %b = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %r = sub <8 x i32> %b, %x
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @and_i32x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i32>, ptr %xp, align 1
  %y = load volatile <8 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %s, i64 0
  %b = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %r = and <8 x i32> %b, %x
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @or_i32x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i32>, ptr %xp, align 1
  %y = load volatile <8 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %s, i64 0
  %b = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %r = or <8 x i32> %x, %b
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @xor_i32x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i32>, ptr %xp, align 1
  %y = load volatile <8 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %s, i64 0
  %b = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %r = xor <8 x i32> %x, %b
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @mul_i32x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i32>, ptr %xp, align 1
  %y = load volatile <8 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %s, i64 0
  %b = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %r = mul <8 x i32> %x, %b
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @smin_i32x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i32>, ptr %xp, align 1
  %y = load volatile <8 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %s, i64 0
  %b = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %r = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %x, <8 x i32> %b)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @umax_i32x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i32>, ptr %xp, align 1
  %y = load volatile <8 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %s, i64 0
  %b = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %r = call <8 x i32> @llvm.umax.v8i32(<8 x i32> %b, <8 x i32> %x)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @select_gt_i32x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i32>, ptr %xp, align 1
  %y = load volatile <8 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %s, i64 0
  %b = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %c = icmp sgt <8 x i32> %x, %b
  %r = select <8 x i1> %c, <8 x i32> %x, <8 x i32> %y
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @select_eq_i32x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i32>, ptr %xp, align 1
  %y = load volatile <8 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %s, i64 0
  %b = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %c = icmp eq <8 x i32> %b, %x
  %r = select <8 x i1> %c, <8 x i32> %y, <8 x i32> %x
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @select_bgt_i32x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i32>, ptr %xp, align 1
  %y = load volatile <8 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %s, i64 0
  %b = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %c = icmp sgt <8 x i32> %b, %x
  %r = select <8 x i1> %c, <8 x i32> %x, <8 x i32> %y
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @select_ule_i32x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i32>, ptr %xp, align 1
  %y = load volatile <8 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <8 x i32> poison, i32 %s, i64 0
  %b = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %c = icmp ule <8 x i32> %b, %x
  %r = select <8 x i1> %c, <8 x i32> %x, <8 x i32> %y
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @add_i32x16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x i32>, ptr %xp, align 1
  %y = load volatile <16 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <16 x i32> poison, i32 %s, i64 0
  %b = shufflevector <16 x i32> %i, <16 x i32> poison, <16 x i32> zeroinitializer
  %r = add <16 x i32> %x, %b
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @sub_i32x16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x i32>, ptr %xp, align 1
  %y = load volatile <16 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <16 x i32> poison, i32 %s, i64 0
  %b = shufflevector <16 x i32> %i, <16 x i32> poison, <16 x i32> zeroinitializer
  %r = sub <16 x i32> %x, %b
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @rsub_i32x16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x i32>, ptr %xp, align 1
  %y = load volatile <16 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <16 x i32> poison, i32 %s, i64 0
  %b = shufflevector <16 x i32> %i, <16 x i32> poison, <16 x i32> zeroinitializer
  %r = sub <16 x i32> %b, %x
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @and_i32x16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x i32>, ptr %xp, align 1
  %y = load volatile <16 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <16 x i32> poison, i32 %s, i64 0
  %b = shufflevector <16 x i32> %i, <16 x i32> poison, <16 x i32> zeroinitializer
  %r = and <16 x i32> %b, %x
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @or_i32x16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x i32>, ptr %xp, align 1
  %y = load volatile <16 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <16 x i32> poison, i32 %s, i64 0
  %b = shufflevector <16 x i32> %i, <16 x i32> poison, <16 x i32> zeroinitializer
  %r = or <16 x i32> %x, %b
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @xor_i32x16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x i32>, ptr %xp, align 1
  %y = load volatile <16 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <16 x i32> poison, i32 %s, i64 0
  %b = shufflevector <16 x i32> %i, <16 x i32> poison, <16 x i32> zeroinitializer
  %r = xor <16 x i32> %x, %b
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @mul_i32x16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x i32>, ptr %xp, align 1
  %y = load volatile <16 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <16 x i32> poison, i32 %s, i64 0
  %b = shufflevector <16 x i32> %i, <16 x i32> poison, <16 x i32> zeroinitializer
  %r = mul <16 x i32> %x, %b
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @smin_i32x16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x i32>, ptr %xp, align 1
  %y = load volatile <16 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <16 x i32> poison, i32 %s, i64 0
  %b = shufflevector <16 x i32> %i, <16 x i32> poison, <16 x i32> zeroinitializer
  %r = call <16 x i32> @llvm.smin.v16i32(<16 x i32> %x, <16 x i32> %b)
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @umax_i32x16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x i32>, ptr %xp, align 1
  %y = load volatile <16 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <16 x i32> poison, i32 %s, i64 0
  %b = shufflevector <16 x i32> %i, <16 x i32> poison, <16 x i32> zeroinitializer
  %r = call <16 x i32> @llvm.umax.v16i32(<16 x i32> %b, <16 x i32> %x)
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @select_gt_i32x16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x i32>, ptr %xp, align 1
  %y = load volatile <16 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <16 x i32> poison, i32 %s, i64 0
  %b = shufflevector <16 x i32> %i, <16 x i32> poison, <16 x i32> zeroinitializer
  %c = icmp sgt <16 x i32> %x, %b
  %r = select <16 x i1> %c, <16 x i32> %x, <16 x i32> %y
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @select_eq_i32x16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x i32>, ptr %xp, align 1
  %y = load volatile <16 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <16 x i32> poison, i32 %s, i64 0
  %b = shufflevector <16 x i32> %i, <16 x i32> poison, <16 x i32> zeroinitializer
  %c = icmp eq <16 x i32> %b, %x
  %r = select <16 x i1> %c, <16 x i32> %y, <16 x i32> %x
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @select_bgt_i32x16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x i32>, ptr %xp, align 1
  %y = load volatile <16 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <16 x i32> poison, i32 %s, i64 0
  %b = shufflevector <16 x i32> %i, <16 x i32> poison, <16 x i32> zeroinitializer
  %c = icmp sgt <16 x i32> %b, %x
  %r = select <16 x i1> %c, <16 x i32> %x, <16 x i32> %y
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @select_ule_i32x16(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <16 x i32>, ptr %xp, align 1
  %y = load volatile <16 x i32>, ptr %yp, align 1
  %s = load i32, ptr %p, align 1
  %i = insertelement <16 x i32> poison, i32 %s, i64 0
  %b = shufflevector <16 x i32> %i, <16 x i32> poison, <16 x i32> zeroinitializer
  %c = icmp ule <16 x i32> %b, %x
  %r = select <16 x i1> %c, <16 x i32> %x, <16 x i32> %y
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @add_i64x2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x i64>, ptr %xp, align 1
  %y = load volatile <2 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %s, i64 0
  %b = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %r = add <2 x i64> %x, %b
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @sub_i64x2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x i64>, ptr %xp, align 1
  %y = load volatile <2 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %s, i64 0
  %b = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %r = sub <2 x i64> %x, %b
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @rsub_i64x2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x i64>, ptr %xp, align 1
  %y = load volatile <2 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %s, i64 0
  %b = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %r = sub <2 x i64> %b, %x
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @and_i64x2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x i64>, ptr %xp, align 1
  %y = load volatile <2 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %s, i64 0
  %b = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %r = and <2 x i64> %b, %x
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @or_i64x2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x i64>, ptr %xp, align 1
  %y = load volatile <2 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %s, i64 0
  %b = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %r = or <2 x i64> %x, %b
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @xor_i64x2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x i64>, ptr %xp, align 1
  %y = load volatile <2 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %s, i64 0
  %b = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %r = xor <2 x i64> %x, %b
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @mul_i64x2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x i64>, ptr %xp, align 1
  %y = load volatile <2 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %s, i64 0
  %b = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %r = mul <2 x i64> %x, %b
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @smin_i64x2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x i64>, ptr %xp, align 1
  %y = load volatile <2 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %s, i64 0
  %b = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %r = call <2 x i64> @llvm.smin.v2i64(<2 x i64> %x, <2 x i64> %b)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @umax_i64x2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x i64>, ptr %xp, align 1
  %y = load volatile <2 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %s, i64 0
  %b = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %r = call <2 x i64> @llvm.umax.v2i64(<2 x i64> %b, <2 x i64> %x)
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @select_gt_i64x2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x i64>, ptr %xp, align 1
  %y = load volatile <2 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %s, i64 0
  %b = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %c = icmp sgt <2 x i64> %x, %b
  %r = select <2 x i1> %c, <2 x i64> %x, <2 x i64> %y
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @select_eq_i64x2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x i64>, ptr %xp, align 1
  %y = load volatile <2 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %s, i64 0
  %b = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %c = icmp eq <2 x i64> %b, %x
  %r = select <2 x i1> %c, <2 x i64> %y, <2 x i64> %x
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @select_bgt_i64x2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x i64>, ptr %xp, align 1
  %y = load volatile <2 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %s, i64 0
  %b = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %c = icmp sgt <2 x i64> %b, %x
  %r = select <2 x i1> %c, <2 x i64> %x, <2 x i64> %y
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @select_ule_i64x2(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <2 x i64>, ptr %xp, align 1
  %y = load volatile <2 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <2 x i64> poison, i64 %s, i64 0
  %b = shufflevector <2 x i64> %i, <2 x i64> poison, <2 x i32> zeroinitializer
  %c = icmp ule <2 x i64> %b, %x
  %r = select <2 x i1> %c, <2 x i64> %x, <2 x i64> %y
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @add_i64x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i64>, ptr %xp, align 1
  %y = load volatile <4 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %s, i64 0
  %b = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %r = add <4 x i64> %x, %b
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @sub_i64x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i64>, ptr %xp, align 1
  %y = load volatile <4 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %s, i64 0
  %b = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %r = sub <4 x i64> %x, %b
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @rsub_i64x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i64>, ptr %xp, align 1
  %y = load volatile <4 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %s, i64 0
  %b = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %r = sub <4 x i64> %b, %x
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @and_i64x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i64>, ptr %xp, align 1
  %y = load volatile <4 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %s, i64 0
  %b = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %r = and <4 x i64> %b, %x
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @or_i64x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i64>, ptr %xp, align 1
  %y = load volatile <4 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %s, i64 0
  %b = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %r = or <4 x i64> %x, %b
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @xor_i64x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i64>, ptr %xp, align 1
  %y = load volatile <4 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %s, i64 0
  %b = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %r = xor <4 x i64> %x, %b
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @mul_i64x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i64>, ptr %xp, align 1
  %y = load volatile <4 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %s, i64 0
  %b = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %r = mul <4 x i64> %x, %b
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @smin_i64x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i64>, ptr %xp, align 1
  %y = load volatile <4 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %s, i64 0
  %b = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %r = call <4 x i64> @llvm.smin.v4i64(<4 x i64> %x, <4 x i64> %b)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @umax_i64x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i64>, ptr %xp, align 1
  %y = load volatile <4 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %s, i64 0
  %b = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %r = call <4 x i64> @llvm.umax.v4i64(<4 x i64> %b, <4 x i64> %x)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @select_gt_i64x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i64>, ptr %xp, align 1
  %y = load volatile <4 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %s, i64 0
  %b = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %c = icmp sgt <4 x i64> %x, %b
  %r = select <4 x i1> %c, <4 x i64> %x, <4 x i64> %y
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @select_eq_i64x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i64>, ptr %xp, align 1
  %y = load volatile <4 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %s, i64 0
  %b = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %c = icmp eq <4 x i64> %b, %x
  %r = select <4 x i1> %c, <4 x i64> %y, <4 x i64> %x
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @select_bgt_i64x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i64>, ptr %xp, align 1
  %y = load volatile <4 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %s, i64 0
  %b = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %c = icmp sgt <4 x i64> %b, %x
  %r = select <4 x i1> %c, <4 x i64> %x, <4 x i64> %y
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @select_ule_i64x4(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x i64>, ptr %xp, align 1
  %y = load volatile <4 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <4 x i64> poison, i64 %s, i64 0
  %b = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %c = icmp ule <4 x i64> %b, %x
  %r = select <4 x i1> %c, <4 x i64> %x, <4 x i64> %y
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @add_i64x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i64>, ptr %xp, align 1
  %y = load volatile <8 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <8 x i64> poison, i64 %s, i64 0
  %b = shufflevector <8 x i64> %i, <8 x i64> poison, <8 x i32> zeroinitializer
  %r = add <8 x i64> %x, %b
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @sub_i64x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i64>, ptr %xp, align 1
  %y = load volatile <8 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <8 x i64> poison, i64 %s, i64 0
  %b = shufflevector <8 x i64> %i, <8 x i64> poison, <8 x i32> zeroinitializer
  %r = sub <8 x i64> %x, %b
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @rsub_i64x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i64>, ptr %xp, align 1
  %y = load volatile <8 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <8 x i64> poison, i64 %s, i64 0
  %b = shufflevector <8 x i64> %i, <8 x i64> poison, <8 x i32> zeroinitializer
  %r = sub <8 x i64> %b, %x
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @and_i64x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i64>, ptr %xp, align 1
  %y = load volatile <8 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <8 x i64> poison, i64 %s, i64 0
  %b = shufflevector <8 x i64> %i, <8 x i64> poison, <8 x i32> zeroinitializer
  %r = and <8 x i64> %b, %x
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @or_i64x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i64>, ptr %xp, align 1
  %y = load volatile <8 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <8 x i64> poison, i64 %s, i64 0
  %b = shufflevector <8 x i64> %i, <8 x i64> poison, <8 x i32> zeroinitializer
  %r = or <8 x i64> %x, %b
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @xor_i64x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i64>, ptr %xp, align 1
  %y = load volatile <8 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <8 x i64> poison, i64 %s, i64 0
  %b = shufflevector <8 x i64> %i, <8 x i64> poison, <8 x i32> zeroinitializer
  %r = xor <8 x i64> %x, %b
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @mul_i64x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i64>, ptr %xp, align 1
  %y = load volatile <8 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <8 x i64> poison, i64 %s, i64 0
  %b = shufflevector <8 x i64> %i, <8 x i64> poison, <8 x i32> zeroinitializer
  %r = mul <8 x i64> %x, %b
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @smin_i64x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i64>, ptr %xp, align 1
  %y = load volatile <8 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <8 x i64> poison, i64 %s, i64 0
  %b = shufflevector <8 x i64> %i, <8 x i64> poison, <8 x i32> zeroinitializer
  %r = call <8 x i64> @llvm.smin.v8i64(<8 x i64> %x, <8 x i64> %b)
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @umax_i64x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i64>, ptr %xp, align 1
  %y = load volatile <8 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <8 x i64> poison, i64 %s, i64 0
  %b = shufflevector <8 x i64> %i, <8 x i64> poison, <8 x i32> zeroinitializer
  %r = call <8 x i64> @llvm.umax.v8i64(<8 x i64> %b, <8 x i64> %x)
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @select_gt_i64x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i64>, ptr %xp, align 1
  %y = load volatile <8 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <8 x i64> poison, i64 %s, i64 0
  %b = shufflevector <8 x i64> %i, <8 x i64> poison, <8 x i32> zeroinitializer
  %c = icmp sgt <8 x i64> %x, %b
  %r = select <8 x i1> %c, <8 x i64> %x, <8 x i64> %y
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @select_eq_i64x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i64>, ptr %xp, align 1
  %y = load volatile <8 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <8 x i64> poison, i64 %s, i64 0
  %b = shufflevector <8 x i64> %i, <8 x i64> poison, <8 x i32> zeroinitializer
  %c = icmp eq <8 x i64> %b, %x
  %r = select <8 x i1> %c, <8 x i64> %y, <8 x i64> %x
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @select_bgt_i64x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i64>, ptr %xp, align 1
  %y = load volatile <8 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <8 x i64> poison, i64 %s, i64 0
  %b = shufflevector <8 x i64> %i, <8 x i64> poison, <8 x i32> zeroinitializer
  %c = icmp sgt <8 x i64> %b, %x
  %r = select <8 x i1> %c, <8 x i64> %x, <8 x i64> %y
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @select_ule_i64x8(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <8 x i64>, ptr %xp, align 1
  %y = load volatile <8 x i64>, ptr %yp, align 1
  %s = load i64, ptr %p, align 1
  %i = insertelement <8 x i64> poison, i64 %s, i64 0
  %b = shufflevector <8 x i64> %i, <8 x i64> poison, <8 x i32> zeroinitializer
  %c = icmp ule <8 x i64> %b, %x
  %r = select <8 x i1> %c, <8 x i64> %x, <8 x i64> %y
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

; Two readers: the broadcast stays in its register.
define void @shared(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load <4 x float>, ptr %xp, align 1
  %y = load <4 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %s, i64 0
  %b = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  %r = fadd <4 x float> %x, %b
  %q = fmul <4 x float> %r, %b
  store <4 x float> %q, ptr %out, align 1
  ret void
}

define void @volatile_read(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load volatile <4 x float>, ptr %xp, align 1
  %y = load volatile <4 x float>, ptr %yp, align 1
  %s = load volatile float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %s, i64 0
  %b = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  %r = fadd <4 x float> %x, %b
  store <4 x float> %r, ptr %out, align 1
  ret void
}

; A store between the read and its reader: the reader reads first.
define void @store_between(ptr %p, ptr %xp, ptr %yp, ptr %out) #0 {
  %x = load <4 x i32>, ptr %xp, align 1
  %s = load i32, ptr %p, align 1
  store i32 7, ptr %p, align 1
  %i = insertelement <4 x i32> poison, i32 %s, i64 0
  %b = shufflevector <4 x i32> %i, <4 x i32> poison, <4 x i32> zeroinitializer
  %r = add <4 x i32> %x, %b
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

; Placement hoists the broadcast out of the loop: it stays in a register.
define void @loop(ptr %p, ptr %xp, ptr %out, i64 %count) #0 {
entry:
  %s = load float, ptr %p, align 1
  %i = insertelement <8 x float> poison, float %s, i64 0
  %b = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  br label %body
body:
  %k = phi i64 [ 0, %entry ], [ %k1, %body ]
  %xa = getelementptr <8 x float>, ptr %xp, i64 %k
  %x = load <8 x float>, ptr %xa, align 1
  %r = fmul <8 x float> %x, %b
  %oa = getelementptr <8 x float>, ptr %out, i64 %k
  store <8 x float> %r, ptr %oa, align 1
  %k1 = add i64 %k, 1
  %done = icmp eq i64 %k1, %count
  br i1 %done, label %exit, label %body
exit:
  ret void
}

; AVX-512F without VL: only the 512-bit operation reads it from memory.
define void @novl_fadd_float4(ptr %p, ptr %xp, ptr %yp, ptr %out) #1 {
  %x = load volatile <4 x float>, ptr %xp, align 1
  %y = load volatile <4 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <4 x float> poison, float %s, i64 0
  %b = shufflevector <4 x float> %i, <4 x float> poison, <4 x i32> zeroinitializer
  %r = fadd <4 x float> %x, %b
  store <4 x float> %r, ptr %out, align 1
  ret void
}

define void @novl_fadd_float16(ptr %p, ptr %xp, ptr %yp, ptr %out) #1 {
  %x = load volatile <16 x float>, ptr %xp, align 1
  %y = load volatile <16 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <16 x float> poison, float %s, i64 0
  %b = shufflevector <16 x float> %i, <16 x float> poison, <16 x i32> zeroinitializer
  %r = fadd <16 x float> %x, %b
  store <16 x float> %r, ptr %out, align 1
  ret void
}

; Without AVX-512: a broadcast and the operation.
define void @avx2_fadd_float8(ptr %p, ptr %xp, ptr %yp, ptr %out) #2 {
  %x = load volatile <8 x float>, ptr %xp, align 1
  %y = load volatile <8 x float>, ptr %yp, align 1
  %s = load float, ptr %p, align 1
  %i = insertelement <8 x float> poison, float %s, i64 0
  %b = shufflevector <8 x float> %i, <8 x float> poison, <8 x i32> zeroinitializer
  %r = fadd <8 x float> %x, %b
  store <8 x float> %r, ptr %out, align 1
  ret void
}

declare <16 x float> @llvm.fma.v16f32(<16 x float>, <16 x float>, <16 x float>)
declare <16 x i32> @llvm.smin.v16i32(<16 x i32>, <16 x i32>)
declare <16 x i32> @llvm.umax.v16i32(<16 x i32>, <16 x i32>)
declare <2 x double> @llvm.fma.v2f64(<2 x double>, <2 x double>, <2 x double>)
declare <2 x i64> @llvm.smin.v2i64(<2 x i64>, <2 x i64>)
declare <2 x i64> @llvm.umax.v2i64(<2 x i64>, <2 x i64>)
declare <4 x double> @llvm.fma.v4f64(<4 x double>, <4 x double>, <4 x double>)
declare <4 x float> @llvm.fma.v4f32(<4 x float>, <4 x float>, <4 x float>)
declare <4 x i32> @llvm.smin.v4i32(<4 x i32>, <4 x i32>)
declare <4 x i32> @llvm.umax.v4i32(<4 x i32>, <4 x i32>)
declare <4 x i64> @llvm.smin.v4i64(<4 x i64>, <4 x i64>)
declare <4 x i64> @llvm.umax.v4i64(<4 x i64>, <4 x i64>)
declare <8 x double> @llvm.fma.v8f64(<8 x double>, <8 x double>, <8 x double>)
declare <8 x float> @llvm.fma.v8f32(<8 x float>, <8 x float>, <8 x float>)
declare <8 x i32> @llvm.smin.v8i32(<8 x i32>, <8 x i32>)
declare <8 x i32> @llvm.umax.v8i32(<8 x i32>, <8 x i32>)
declare <8 x i64> @llvm.smin.v8i64(<8 x i64>, <8 x i64>)
declare <8 x i64> @llvm.umax.v8i64(<8 x i64>, <8 x i64>)

attributes #0 = { "target-cpu"="znver4" }
attributes #1 = { "target-cpu"="x86-64-v3" "target-features"="+avx512f,-avx512vl" }
attributes #2 = { "target-cpu"="haswell" "tune-cpu"="znver4" }
