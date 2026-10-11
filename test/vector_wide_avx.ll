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
