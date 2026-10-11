; vector_wide.ll compiled for haswell (AVX2, FMA): the same operations in
; VEX forms; vector_wide_check.ll runs them against llc's results.

define void @add_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = load <8 x i32>, ptr %in2, align 1
  %r = add <8 x i32> %a, %b
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @sub_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = load <8 x i32>, ptr %in2, align 1
  %r = sub <8 x i32> %a, %b
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @and_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = load <8 x i32>, ptr %in2, align 1
  %r = and <8 x i32> %a, %b
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @or_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = load <8 x i32>, ptr %in2, align 1
  %r = or <8 x i32> %a, %b
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @xor_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = load <8 x i32>, ptr %in2, align 1
  %r = xor <8 x i32> %a, %b
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @mul_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = load <8 x i32>, ptr %in2, align 1
  %r = mul <8 x i32> %a, %b
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @add_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %b = load <16 x i16>, ptr %in2, align 1
  %r = add <16 x i16> %a, %b
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @sub_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %b = load <16 x i16>, ptr %in2, align 1
  %r = sub <16 x i16> %a, %b
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @and_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %b = load <16 x i16>, ptr %in2, align 1
  %r = and <16 x i16> %a, %b
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @or_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %b = load <16 x i16>, ptr %in2, align 1
  %r = or <16 x i16> %a, %b
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @xor_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %b = load <16 x i16>, ptr %in2, align 1
  %r = xor <16 x i16> %a, %b
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @mul_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %b = load <16 x i16>, ptr %in2, align 1
  %r = mul <16 x i16> %a, %b
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @add_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %b = load <4 x i64>, ptr %in2, align 1
  %r = add <4 x i64> %a, %b
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @sub_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %b = load <4 x i64>, ptr %in2, align 1
  %r = sub <4 x i64> %a, %b
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @and_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %b = load <4 x i64>, ptr %in2, align 1
  %r = and <4 x i64> %a, %b
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @or_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %b = load <4 x i64>, ptr %in2, align 1
  %r = or <4 x i64> %a, %b
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @xor_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %b = load <4 x i64>, ptr %in2, align 1
  %r = xor <4 x i64> %a, %b
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @mul_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %b = load <4 x i64>, ptr %in2, align 1
  %r = mul <4 x i64> %a, %b
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @add_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %b = load <16 x i32>, ptr %in2, align 1
  %r = add <16 x i32> %a, %b
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @sub_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %b = load <16 x i32>, ptr %in2, align 1
  %r = sub <16 x i32> %a, %b
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @and_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %b = load <16 x i32>, ptr %in2, align 1
  %r = and <16 x i32> %a, %b
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @or_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %b = load <16 x i32>, ptr %in2, align 1
  %r = or <16 x i32> %a, %b
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @xor_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %b = load <16 x i32>, ptr %in2, align 1
  %r = xor <16 x i32> %a, %b
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @mul_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %b = load <16 x i32>, ptr %in2, align 1
  %r = mul <16 x i32> %a, %b
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @add_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %b = load <32 x i8>, ptr %in2, align 1
  %r = add <32 x i8> %a, %b
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @sub_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %b = load <32 x i8>, ptr %in2, align 1
  %r = sub <32 x i8> %a, %b
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @and_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %b = load <32 x i8>, ptr %in2, align 1
  %r = and <32 x i8> %a, %b
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @or_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %b = load <32 x i8>, ptr %in2, align 1
  %r = or <32 x i8> %a, %b
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @xor_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %b = load <32 x i8>, ptr %in2, align 1
  %r = xor <32 x i8> %a, %b
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @shl_v8i32_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = shl <8 x i32> %a, splat (i32 3)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @lshr_v8i32_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = lshr <8 x i32> %a, splat (i32 3)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @ashr_v8i32_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = ashr <8 x i32> %a, splat (i32 3)
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @shl_v16i16_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r = shl <16 x i16> %a, splat (i16 3)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @lshr_v16i16_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r = lshr <16 x i16> %a, splat (i16 3)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @ashr_v16i16_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r = ashr <16 x i16> %a, splat (i16 3)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @shl_v4i64_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r = shl <4 x i64> %a, splat (i64 3)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @lshr_v4i64_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r = lshr <4 x i64> %a, splat (i64 3)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @shl_v16i8_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = shl <16 x i8> %a, splat (i8 3)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @lshr_v16i8_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = lshr <16 x i8> %a, splat (i8 3)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @ashr_v16i8_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = ashr <16 x i8> %a, splat (i8 3)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @shl_v32i8_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r = shl <32 x i8> %a, splat (i8 3)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @lshr_v32i8_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r = lshr <32 x i8> %a, splat (i8 3)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @ashr_v32i8_3(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r = ashr <32 x i8> %a, splat (i8 3)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @fadd_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x double>, ptr %in, align 1
  %b = load <4 x double>, ptr %in2, align 1
  %r = fadd <4 x double> %a, %b
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @fsub_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x double>, ptr %in, align 1
  %b = load <4 x double>, ptr %in2, align 1
  %r = fsub <4 x double> %a, %b
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @fmul_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x double>, ptr %in, align 1
  %b = load <4 x double>, ptr %in2, align 1
  %r = fmul <4 x double> %a, %b
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @fdiv_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x double>, ptr %in, align 1
  %b = load <4 x double>, ptr %in2, align 1
  %r = fdiv <4 x double> %a, %b
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @fneg_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x double>, ptr %in, align 1
  %r = fneg <4 x double> %a
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @fadd_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x float>, ptr %in, align 1
  %b = load <8 x float>, ptr %in2, align 1
  %r = fadd <8 x float> %a, %b
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @fsub_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x float>, ptr %in, align 1
  %b = load <8 x float>, ptr %in2, align 1
  %r = fsub <8 x float> %a, %b
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @fmul_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x float>, ptr %in, align 1
  %b = load <8 x float>, ptr %in2, align 1
  %r = fmul <8 x float> %a, %b
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @fdiv_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x float>, ptr %in, align 1
  %b = load <8 x float>, ptr %in2, align 1
  %r = fdiv <8 x float> %a, %b
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @fneg_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x float>, ptr %in, align 1
  %r = fneg <8 x float> %a
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @fadd_v8double(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x double>, ptr %in, align 1
  %b = load <8 x double>, ptr %in2, align 1
  %r = fadd <8 x double> %a, %b
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @fsub_v8double(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x double>, ptr %in, align 1
  %b = load <8 x double>, ptr %in2, align 1
  %r = fsub <8 x double> %a, %b
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @fmul_v8double(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x double>, ptr %in, align 1
  %b = load <8 x double>, ptr %in2, align 1
  %r = fmul <8 x double> %a, %b
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @fdiv_v8double(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x double>, ptr %in, align 1
  %b = load <8 x double>, ptr %in2, align 1
  %r = fdiv <8 x double> %a, %b
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @fneg_v8double(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x double>, ptr %in, align 1
  %r = fneg <8 x double> %a
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @sext_v16i8_i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = sext <16 x i8> %a to <16 x i32>
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @zext_v16i8_i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = zext <16 x i8> %a to <16 x i32>
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @sext_v8i16_i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r = sext <8 x i16> %a to <8 x i64>
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @zext_v8i32_i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = zext <8 x i32> %a to <8 x i64>
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @sext_v32i8_i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r = sext <32 x i8> %a to <32 x i16>
  store <32 x i16> %r, ptr %out, align 1
  ret void
}

define void @trunc_v8i64_i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i64>, ptr %in, align 1
  %r = trunc <8 x i64> %a to <8 x i32>
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @trunc_v16i32_i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %r = trunc <16 x i32> %a to <16 x i8>
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @trunc_v32i16_i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i16>, ptr %in, align 1
  %r = trunc <32 x i16> %a to <32 x i8>
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @trunc_v16i32_i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %r = trunc <16 x i32> %a to <16 x i16>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @sitofp_v8i32_float(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = sitofp <8 x i32> %a to <8 x float>
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @sitofp_v8i32_double(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = sitofp <8 x i32> %a to <8 x double>
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @uitofp_v8i32_double(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = uitofp <8 x i32> %a to <8 x double>
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @fptrunc_v8double_float(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x double>, ptr %in, align 1
  %r = fptrunc <8 x double> %a to <8 x float>
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @fpext_v8float_double(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x float>, ptr %in, align 1
  %r = fpext <8 x float> %a to <8 x double>
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @fptosi_v8float_i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %s = ashr <8 x i32> %a, splat (i32 8)
  %f = sitofp <8 x i32> %s to <8 x float>
  %h = fmul <8 x float> %f, splat (float 0.5)
  %r = fptosi <8 x float> %h to <8 x i32>
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @deinterleave_v64i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <64 x i8>, ptr %in, align 1
  %e = shufflevector <64 x i8> %a, <64 x i8> poison, <32 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14, i32 16, i32 18, i32 20, i32 22, i32 24, i32 26, i32 28, i32 30, i32 32, i32 34, i32 36, i32 38, i32 40, i32 42, i32 44, i32 46, i32 48, i32 50, i32 52, i32 54, i32 56, i32 58, i32 60, i32 62>
  %o = shufflevector <64 x i8> %a, <64 x i8> poison, <32 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15, i32 17, i32 19, i32 21, i32 23, i32 25, i32 27, i32 29, i32 31, i32 33, i32 35, i32 37, i32 39, i32 41, i32 43, i32 45, i32 47, i32 49, i32 51, i32 53, i32 55, i32 57, i32 59, i32 61, i32 63>
  %r = add <32 x i8> %e, %o
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @reverse_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = shufflevector <8 x i32> %a, <8 x i32> poison, <8 x i32> <i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0>
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @interleave_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = load <4 x i32>, ptr %in2, align 1
  %r = shufflevector <4 x i32> %a, <4 x i32> %b, <8 x i32> <i32 0, i32 4, i32 1, i32 5, i32 2, i32 6, i32 3, i32 7>
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @splat_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %x = load i32, ptr %in, align 1
  %i = insertelement <8 x i32> poison, i32 %x, i64 0
  %s = shufflevector <8 x i32> %i, <8 x i32> poison, <8 x i32> zeroinitializer
  %b = load <8 x i32>, ptr %in2, align 1
  %r = mul <8 x i32> %s, %b
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @bitcast_v8i32_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %c = bitcast <8 x i32> %a to <4 x i64>
  %r = add <4 x i64> %c, splat (i64 1)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @extract_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = load <8 x i32>, ptr %in2, align 1
  %c = mul <8 x i32> %a, %b
  %x = extractelement <8 x i32> %c, i64 6
  %y = extractelement <8 x i32> %c, i64 1
  %z = add i32 %x, %y
  store i32 %z, ptr %out, align 1
  ret void
}

define void @reduce_add_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = call i32 @llvm.vector.reduce.add.v8i32(<8 x i32> %a)
  store i32 %r, ptr %out, align 1
  ret void
}

define void @reduce_xor_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r = call i8 @llvm.vector.reduce.xor.v32i8(<32 x i8> %a)
  store i8 %r, ptr %out, align 1
  ret void
}

define void @reduce_and_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r = call i64 @llvm.vector.reduce.and.v4i64(<4 x i64> %a)
  store i64 %r, ptr %out, align 1
  ret void
}

define void @reduce_or_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r = call i16 @llvm.vector.reduce.or.v16i16(<16 x i16> %a)
  store i16 %r, ptr %out, align 1
  ret void
}

define void @reduce_add_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %r = call i32 @llvm.vector.reduce.add.v16i32(<16 x i32> %a)
  store i32 %r, ptr %out, align 1
  ret void
}

define void @reduce_add_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r = call i8 @llvm.vector.reduce.add.v32i8(<32 x i8> %a)
  store i8 %r, ptr %out, align 1
  ret void
}

define void @loop_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %acc = phi <8 x i32> [ zeroinitializer, %entry ], [ %acc.next, %loop ]
  %g = getelementptr i32, ptr %in, i64 %i
  %v = load <8 x i32>, ptr %g, align 1
  %m = mul <8 x i32> %v, splat (i32 7)
  %acc.next = add <8 x i32> %acc, %m
  %i.next = add i64 %i, 8
  %c = icmp ult i64 %i.next, 32
  br i1 %c, label %loop, label %done
done:
  store <8 x i32> %acc.next, ptr %out, align 1
  ret void
}

define void @build_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %x0 = load i64, ptr %p0, align 1
  %v0 = insertelement <4 x i64> poison, i64 %x0, i64 0
  %p1 = getelementptr i8, ptr %in, i64 8
  %x1 = load i64, ptr %p1, align 1
  %v1 = insertelement <4 x i64> %v0, i64 %x1, i64 1
  %p2 = getelementptr i8, ptr %in, i64 16
  %x2 = load i64, ptr %p2, align 1
  %v2 = insertelement <4 x i64> %v1, i64 %x2, i64 2
  %p3 = getelementptr i8, ptr %in, i64 24
  %x3 = load i64, ptr %p3, align 1
  %v3 = insertelement <4 x i64> %v2, i64 %x3, i64 3
  %b = load <4 x i64>, ptr %in2, align 1
  %r = add <4 x i64> %v3, %b
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @build_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %x0 = load i32, ptr %p0, align 1
  %v0 = insertelement <8 x i32> poison, i32 %x0, i64 0
  %p1 = getelementptr i8, ptr %in, i64 4
  %x1 = load i32, ptr %p1, align 1
  %v1 = insertelement <8 x i32> %v0, i32 %x1, i64 5
  %p2 = getelementptr i8, ptr %in, i64 8
  %x2 = load i32, ptr %p2, align 1
  %v2 = insertelement <8 x i32> %v1, i32 %x2, i64 2
  %p3 = getelementptr i8, ptr %in, i64 12
  %x3 = load i32, ptr %p3, align 1
  %v3 = insertelement <8 x i32> %v2, i32 %x3, i64 7
  %p4 = getelementptr i8, ptr %in, i64 16
  %x4 = load i32, ptr %p4, align 1
  %v4 = insertelement <8 x i32> %v3, i32 %x4, i64 4
  %p5 = getelementptr i8, ptr %in, i64 20
  %x5 = load i32, ptr %p5, align 1
  %v5 = insertelement <8 x i32> %v4, i32 %x5, i64 1
  %p6 = getelementptr i8, ptr %in, i64 24
  %x6 = load i32, ptr %p6, align 1
  %v6 = insertelement <8 x i32> %v5, i32 %x6, i64 6
  %p7 = getelementptr i8, ptr %in, i64 28
  %x7 = load i32, ptr %p7, align 1
  %v7 = insertelement <8 x i32> %v6, i32 %x7, i64 3
  %b = load <8 x i32>, ptr %in2, align 1
  %r = add <8 x i32> %v7, %b
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @build_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %x0 = load i16, ptr %p0, align 1
  %v0 = insertelement <16 x i16> poison, i16 %x0, i64 0
  %p1 = getelementptr i8, ptr %in, i64 2
  %x1 = load i16, ptr %p1, align 1
  %v1 = insertelement <16 x i16> %v0, i16 %x1, i64 5
  %p2 = getelementptr i8, ptr %in, i64 4
  %x2 = load i16, ptr %p2, align 1
  %v2 = insertelement <16 x i16> %v1, i16 %x2, i64 10
  %p3 = getelementptr i8, ptr %in, i64 6
  %x3 = load i16, ptr %p3, align 1
  %v3 = insertelement <16 x i16> %v2, i16 %x3, i64 15
  %p4 = getelementptr i8, ptr %in, i64 8
  %x4 = load i16, ptr %p4, align 1
  %v4 = insertelement <16 x i16> %v3, i16 %x4, i64 4
  %p5 = getelementptr i8, ptr %in, i64 10
  %x5 = load i16, ptr %p5, align 1
  %v5 = insertelement <16 x i16> %v4, i16 %x5, i64 9
  %p6 = getelementptr i8, ptr %in, i64 12
  %x6 = load i16, ptr %p6, align 1
  %v6 = insertelement <16 x i16> %v5, i16 %x6, i64 14
  %p7 = getelementptr i8, ptr %in, i64 14
  %x7 = load i16, ptr %p7, align 1
  %v7 = insertelement <16 x i16> %v6, i16 %x7, i64 3
  %p8 = getelementptr i8, ptr %in, i64 16
  %x8 = load i16, ptr %p8, align 1
  %v8 = insertelement <16 x i16> %v7, i16 %x8, i64 8
  %p9 = getelementptr i8, ptr %in, i64 18
  %x9 = load i16, ptr %p9, align 1
  %v9 = insertelement <16 x i16> %v8, i16 %x9, i64 13
  %p10 = getelementptr i8, ptr %in, i64 20
  %x10 = load i16, ptr %p10, align 1
  %v10 = insertelement <16 x i16> %v9, i16 %x10, i64 2
  %p11 = getelementptr i8, ptr %in, i64 22
  %x11 = load i16, ptr %p11, align 1
  %v11 = insertelement <16 x i16> %v10, i16 %x11, i64 7
  %p12 = getelementptr i8, ptr %in, i64 24
  %x12 = load i16, ptr %p12, align 1
  %v12 = insertelement <16 x i16> %v11, i16 %x12, i64 12
  %p13 = getelementptr i8, ptr %in, i64 26
  %x13 = load i16, ptr %p13, align 1
  %v13 = insertelement <16 x i16> %v12, i16 %x13, i64 1
  %p14 = getelementptr i8, ptr %in, i64 28
  %x14 = load i16, ptr %p14, align 1
  %v14 = insertelement <16 x i16> %v13, i16 %x14, i64 6
  %p15 = getelementptr i8, ptr %in, i64 30
  %x15 = load i16, ptr %p15, align 1
  %v15 = insertelement <16 x i16> %v14, i16 %x15, i64 11
  %b = load <16 x i16>, ptr %in2, align 1
  %r = add <16 x i16> %v15, %b
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @build_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %x0 = load i8, ptr %p0, align 1
  %v0 = insertelement <32 x i8> poison, i8 %x0, i64 0
  %p1 = getelementptr i8, ptr %in, i64 1
  %x1 = load i8, ptr %p1, align 1
  %v1 = insertelement <32 x i8> %v0, i8 %x1, i64 5
  %p2 = getelementptr i8, ptr %in, i64 2
  %x2 = load i8, ptr %p2, align 1
  %v2 = insertelement <32 x i8> %v1, i8 %x2, i64 10
  %p3 = getelementptr i8, ptr %in, i64 3
  %x3 = load i8, ptr %p3, align 1
  %v3 = insertelement <32 x i8> %v2, i8 %x3, i64 15
  %p4 = getelementptr i8, ptr %in, i64 4
  %x4 = load i8, ptr %p4, align 1
  %v4 = insertelement <32 x i8> %v3, i8 %x4, i64 20
  %p5 = getelementptr i8, ptr %in, i64 5
  %x5 = load i8, ptr %p5, align 1
  %v5 = insertelement <32 x i8> %v4, i8 %x5, i64 25
  %p6 = getelementptr i8, ptr %in, i64 6
  %x6 = load i8, ptr %p6, align 1
  %v6 = insertelement <32 x i8> %v5, i8 %x6, i64 30
  %p7 = getelementptr i8, ptr %in, i64 7
  %x7 = load i8, ptr %p7, align 1
  %v7 = insertelement <32 x i8> %v6, i8 %x7, i64 3
  %p8 = getelementptr i8, ptr %in, i64 8
  %x8 = load i8, ptr %p8, align 1
  %v8 = insertelement <32 x i8> %v7, i8 %x8, i64 8
  %p9 = getelementptr i8, ptr %in, i64 9
  %x9 = load i8, ptr %p9, align 1
  %v9 = insertelement <32 x i8> %v8, i8 %x9, i64 13
  %p10 = getelementptr i8, ptr %in, i64 10
  %x10 = load i8, ptr %p10, align 1
  %v10 = insertelement <32 x i8> %v9, i8 %x10, i64 18
  %p11 = getelementptr i8, ptr %in, i64 11
  %x11 = load i8, ptr %p11, align 1
  %v11 = insertelement <32 x i8> %v10, i8 %x11, i64 23
  %p12 = getelementptr i8, ptr %in, i64 12
  %x12 = load i8, ptr %p12, align 1
  %v12 = insertelement <32 x i8> %v11, i8 %x12, i64 28
  %p13 = getelementptr i8, ptr %in, i64 13
  %x13 = load i8, ptr %p13, align 1
  %v13 = insertelement <32 x i8> %v12, i8 %x13, i64 1
  %p14 = getelementptr i8, ptr %in, i64 14
  %x14 = load i8, ptr %p14, align 1
  %v14 = insertelement <32 x i8> %v13, i8 %x14, i64 6
  %p15 = getelementptr i8, ptr %in, i64 15
  %x15 = load i8, ptr %p15, align 1
  %v15 = insertelement <32 x i8> %v14, i8 %x15, i64 11
  %p16 = getelementptr i8, ptr %in, i64 16
  %x16 = load i8, ptr %p16, align 1
  %v16 = insertelement <32 x i8> %v15, i8 %x16, i64 16
  %p17 = getelementptr i8, ptr %in, i64 17
  %x17 = load i8, ptr %p17, align 1
  %v17 = insertelement <32 x i8> %v16, i8 %x17, i64 21
  %p18 = getelementptr i8, ptr %in, i64 18
  %x18 = load i8, ptr %p18, align 1
  %v18 = insertelement <32 x i8> %v17, i8 %x18, i64 26
  %p19 = getelementptr i8, ptr %in, i64 19
  %x19 = load i8, ptr %p19, align 1
  %v19 = insertelement <32 x i8> %v18, i8 %x19, i64 31
  %p20 = getelementptr i8, ptr %in, i64 20
  %x20 = load i8, ptr %p20, align 1
  %v20 = insertelement <32 x i8> %v19, i8 %x20, i64 4
  %p21 = getelementptr i8, ptr %in, i64 21
  %x21 = load i8, ptr %p21, align 1
  %v21 = insertelement <32 x i8> %v20, i8 %x21, i64 9
  %p22 = getelementptr i8, ptr %in, i64 22
  %x22 = load i8, ptr %p22, align 1
  %v22 = insertelement <32 x i8> %v21, i8 %x22, i64 14
  %p23 = getelementptr i8, ptr %in, i64 23
  %x23 = load i8, ptr %p23, align 1
  %v23 = insertelement <32 x i8> %v22, i8 %x23, i64 19
  %p24 = getelementptr i8, ptr %in, i64 24
  %x24 = load i8, ptr %p24, align 1
  %v24 = insertelement <32 x i8> %v23, i8 %x24, i64 24
  %p25 = getelementptr i8, ptr %in, i64 25
  %x25 = load i8, ptr %p25, align 1
  %v25 = insertelement <32 x i8> %v24, i8 %x25, i64 29
  %p26 = getelementptr i8, ptr %in, i64 26
  %x26 = load i8, ptr %p26, align 1
  %v26 = insertelement <32 x i8> %v25, i8 %x26, i64 2
  %p27 = getelementptr i8, ptr %in, i64 27
  %x27 = load i8, ptr %p27, align 1
  %v27 = insertelement <32 x i8> %v26, i8 %x27, i64 7
  %p28 = getelementptr i8, ptr %in, i64 28
  %x28 = load i8, ptr %p28, align 1
  %v28 = insertelement <32 x i8> %v27, i8 %x28, i64 12
  %p29 = getelementptr i8, ptr %in, i64 29
  %x29 = load i8, ptr %p29, align 1
  %v29 = insertelement <32 x i8> %v28, i8 %x29, i64 17
  %p30 = getelementptr i8, ptr %in, i64 30
  %x30 = load i8, ptr %p30, align 1
  %v30 = insertelement <32 x i8> %v29, i8 %x30, i64 22
  %p31 = getelementptr i8, ptr %in, i64 31
  %x31 = load i8, ptr %p31, align 1
  %v31 = insertelement <32 x i8> %v30, i8 %x31, i64 27
  %b = load <32 x i8>, ptr %in2, align 1
  %r = add <32 x i8> %v31, %b
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @build_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %x0 = load double, ptr %p0, align 1
  %v0 = insertelement <4 x double> poison, double %x0, i64 0
  %p1 = getelementptr i8, ptr %in, i64 8
  %x1 = load double, ptr %p1, align 1
  %v1 = insertelement <4 x double> %v0, double %x1, i64 1
  %p2 = getelementptr i8, ptr %in, i64 16
  %x2 = load double, ptr %p2, align 1
  %v2 = insertelement <4 x double> %v1, double %x2, i64 2
  %p3 = getelementptr i8, ptr %in, i64 24
  %x3 = load double, ptr %p3, align 1
  %v3 = insertelement <4 x double> %v2, double %x3, i64 3
  %b = load <4 x double>, ptr %in2, align 1
  %r = fadd <4 x double> %v3, %b
  store <4 x double> %r, ptr %out, align 1
  ret void
}

define void @build_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %p0 = getelementptr i8, ptr %in, i64 0
  %x0 = load float, ptr %p0, align 1
  %v0 = insertelement <8 x float> poison, float %x0, i64 0
  %p1 = getelementptr i8, ptr %in, i64 4
  %x1 = load float, ptr %p1, align 1
  %v1 = insertelement <8 x float> %v0, float %x1, i64 5
  %p2 = getelementptr i8, ptr %in, i64 8
  %x2 = load float, ptr %p2, align 1
  %v2 = insertelement <8 x float> %v1, float %x2, i64 2
  %p3 = getelementptr i8, ptr %in, i64 12
  %x3 = load float, ptr %p3, align 1
  %v3 = insertelement <8 x float> %v2, float %x3, i64 7
  %p4 = getelementptr i8, ptr %in, i64 16
  %x4 = load float, ptr %p4, align 1
  %v4 = insertelement <8 x float> %v3, float %x4, i64 4
  %p5 = getelementptr i8, ptr %in, i64 20
  %x5 = load float, ptr %p5, align 1
  %v5 = insertelement <8 x float> %v4, float %x5, i64 1
  %p6 = getelementptr i8, ptr %in, i64 24
  %x6 = load float, ptr %p6, align 1
  %v6 = insertelement <8 x float> %v5, float %x6, i64 6
  %p7 = getelementptr i8, ptr %in, i64 28
  %x7 = load float, ptr %p7, align 1
  %v7 = insertelement <8 x float> %v6, float %x7, i64 3
  %b = load <8 x float>, ptr %in2, align 1
  %r = fadd <8 x float> %v7, %b
  store <8 x float> %r, ptr %out, align 1
  ret void
}

define void @trunc_v8i64_i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i64>, ptr %in, align 1
  %r = trunc <8 x i64> %a to <8 x i8>
  store <8 x i8> %r, ptr %out, align 1
  ret void
}

define void @trunc_v16i64_i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i64>, ptr %in, align 1
  %r = trunc <16 x i64> %a to <16 x i16>
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @zext_v16i8_i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r = zext <16 x i8> %a to <16 x i64>
  store <16 x i64> %r, ptr %out, align 1
  ret void
}

define void @sext_v8i8_i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i8>, ptr %in, align 1
  %r = sext <8 x i8> %a to <8 x i64>
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @sext_v16i16_i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r = sext <16 x i16> %a to <16 x i64>
  store <16 x i64> %r, ptr %out, align 1
  ret void
}

define void @trunc_v32i32_i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i32>, ptr %in, align 1
  %r = trunc <32 x i32> %a to <32 x i8>
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @mul_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %b = load <16 x i8>, ptr %in2, align 1
  %r = mul <16 x i8> %a, %b
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @mul_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %b = load <32 x i8>, ptr %in2, align 1
  %r = mul <32 x i8> %a, %b
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @mul_v8i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i8>, ptr %in, align 1
  %b = load <8 x i8>, ptr %in2, align 1
  %r = mul <8 x i8> %a, %b
  store <8 x i8> %r, ptr %out, align 1
  ret void
}

define void @lshr_lanes_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r = lshr <4 x i64> %a, <i64 32, i64 40, i64 48, i64 56>
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @shl_lanes_v2i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i64>, ptr %in, align 1
  %r = shl <2 x i64> %a, <i64 5, i64 9>
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @lshr_lanes_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r = lshr <8 x i32> %a, <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @ashr_lanes_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r = ashr <4 x i32> %a, <i32 31, i32 0, i32 7, i32 12>
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @ashr_v4i64_13(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r = ashr <4 x i64> %a, <i64 13, i64 13, i64 13, i64 13>
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @ashr_v2i64_63(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i64>, ptr %in, align 1
  %r = ashr <2 x i64> %a, <i64 63, i64 63>
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @zext_v3i8_i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <3 x i8>, ptr %in, align 1
  %r = zext <3 x i8> %a to <3 x i64>
  store <3 x i64> %r, ptr %out, align 1
  ret void
}

define void @fmuladd_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x float>, ptr %in, align 1
  %b = load <8 x float>, ptr %in2, align 1
  %r = call <8 x float> @llvm.fmuladd.v8f32(<8 x float> %a, <8 x float> %b, <8 x float> %a)
  store <8 x float> %r, ptr %out, align 1
  ret void
}

declare <8 x float> @llvm.fmuladd.v8f32(<8 x float>, <8 x float>, <8 x float>)
declare i16 @llvm.vector.reduce.or.v16i16(<16 x i16>)
declare i32 @llvm.vector.reduce.add.v16i32(<16 x i32>)
declare i32 @llvm.vector.reduce.add.v8i32(<8 x i32>)
declare i64 @llvm.vector.reduce.and.v4i64(<4 x i64>)
declare i8 @llvm.vector.reduce.add.v32i8(<32 x i8>)
declare i8 @llvm.vector.reduce.xor.v32i8(<32 x i8>)
attributes #0 = { "target-cpu"="haswell" }
