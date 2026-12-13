target triple = "x86_64-unknown-linux-gnu"

; With no AVX-512VL and no mask-to-vector instruction, split only the
; compare and sign extension. The approximate reciprocal stays ZMM.
define void @reciprocal_no_vl(ptr %in, ptr %out) #0 {
  %x = load <16 x float>, ptr %in, align 64
  %nz = fcmp one <16 x float> %x, zeroinitializer
  %inv = call <16 x float> @llvm.x86.avx512.rsqrt14.ps.512(<16 x float> %x, <16 x float> poison, i16 -1)
  %r = select <16 x i1> %nz, <16 x float> %inv, <16 x float> zeroinitializer
  store <16 x float> %r, ptr %out, align 64
  ret void
}

define void @min_round(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <16 x float>, ptr %a, align 4
  %y = load <16 x float>, ptr %b, align 4
  %r = call <16 x float> @llvm.x86.avx512.min.ps.512(<16 x float> %x, <16 x float> %y, i32 8)
  store <16 x float> %r, ptr %out, align 4
  ret void
}

define void @round_merge(ptr %a, ptr %b, i16 %mask, ptr %out) #0 {
  %x = load <16 x float>, ptr %a, align 4
  %old = load <16 x float>, ptr %b, align 4
  %r = call <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float> %x, i32 9, <16 x float> %old, i16 %mask, i32 4)
  store <16 x float> %r, ptr %out, align 4
  ret void
}

define void @exponent(ptr %a, ptr %out) #0 {
  %x = load <8 x double>, ptr %a, align 8
  %r = call <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double> %x, <8 x double> poison, i8 -1, i32 4)
  store <8 x double> %r, ptr %out, align 8
  ret void
}

define void @mantissa(ptr %a, ptr %out) #0 {
  %x = load <8 x double>, ptr %a, align 8
  %r = call <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double> %x, i32 0, <8 x double> poison, i8 -1, i32 8)
  store <8 x double> %r, ptr %out, align 8
  ret void
}

define void @to_half(ptr %a, ptr %b, i16 %mask, ptr %out) #0 {
  %x = load <16 x float>, ptr %a, align 4
  %old = load <16 x i16>, ptr %b, align 2
  %r = call <16 x i16> @llvm.x86.avx512.mask.vcvtps2ph.512(<16 x float> %x, i32 4, <16 x i16> %old, i16 %mask)
  store <16 x i16> %r, ptr %out, align 2
  ret void
}

define void @shift_count(ptr %a, i32 %n, ptr %out) #0 {
  %x = load <16 x i32>, ptr %a, align 4
  %r = call <16 x i32> @llvm.x86.avx512.psrai.d.512(<16 x i32> %x, i32 %n)
  store <16 x i32> %r, ptr %out, align 4
  ret void
}

define void @shift_imm(ptr %a, ptr %out) #0 {
  %x = load <8 x i64>, ptr %a, align 8
  %r = call <8 x i64> @llvm.x86.avx512.psrli.q.512(<8 x i64> %x, i32 33)
  store <8 x i64> %r, ptr %out, align 8
  ret void
}

define void @dot_product(ptr %a, ptr %b, ptr %acc, ptr %out) #1 {
  %s = load <16 x i32>, ptr %acc, align 4
  %x = load <64 x i8>, ptr %a, align 4
  %y = load <64 x i8>, ptr %b, align 4
  %r = call <16 x i32> @llvm.x86.avx512.vpdpbusds.512(<16 x i32> %s, <64 x i8> %x, <64 x i8> %y)
  store <16 x i32> %r, ptr %out, align 4
  ret void
}

declare <16 x float> @llvm.x86.avx512.rsqrt14.ps.512(<16 x float>, <16 x float>, i16)
declare <16 x float> @llvm.x86.avx512.min.ps.512(<16 x float>, <16 x float>, i32 immarg)
declare <16 x float> @llvm.x86.avx512.mask.rndscale.ps.512(<16 x float>, i32 immarg, <16 x float>, i16, i32 immarg)
declare <8 x double> @llvm.x86.avx512.mask.getexp.pd.512(<8 x double>, <8 x double>, i8, i32 immarg)
declare <8 x double> @llvm.x86.avx512.mask.getmant.pd.512(<8 x double>, i32 immarg, <8 x double>, i8, i32 immarg)
declare <16 x i16> @llvm.x86.avx512.mask.vcvtps2ph.512(<16 x float>, i32 immarg, <16 x i16>, i16)
declare <16 x i32> @llvm.x86.avx512.psrai.d.512(<16 x i32>, i32)
declare <8 x i64> @llvm.x86.avx512.psrli.q.512(<8 x i64>, i32)
declare <16 x i32> @llvm.x86.avx512.vpdpbusds.512(<16 x i32>, <64 x i8>, <64 x i8>)

attributes #0 = { "target-features"="+avx512f" }
attributes #1 = { "target-features"="+avx512f,+avx512vnni" }

define void @scale_down(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <16 x float>, ptr %a, align 4
  %y = load <16 x float>, ptr %b, align 4
  %r = call <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float> %x, <16 x float> %y, <16 x float> poison, i16 -1, i32 9)
  store <16 x float> %r, ptr %out, align 4
  ret void
}

define void @half_min(ptr %a, ptr %b, ptr %out) #2 {
  %x = load <32 x half>, ptr %a, align 2
  %y = load <32 x half>, ptr %b, align 2
  %min = call <32 x half> @llvm.x86.avx512fp16.min.ph.512(<32 x half> %x, <32 x half> %y, i32 8)
  %r = call <32 x half> @llvm.x86.avx512fp16.mask.rcp.ph.512(<32 x half> %min, <32 x half> poison, i32 -1)
  store <32 x half> %r, ptr %out, align 2
  ret void
}

declare <16 x float> @llvm.x86.avx512.mask.scalef.ps.512(<16 x float>, <16 x float>, <16 x float>, i16, i32 immarg)
declare <32 x half> @llvm.x86.avx512fp16.min.ph.512(<32 x half>, <32 x half>, i32 immarg)
declare <32 x half> @llvm.x86.avx512fp16.mask.rcp.ph.512(<32 x half>, <32 x half>, i32)
attributes #2 = { "target-features"="+avx512f,+avx512bw,+avx512fp16" }

define void @half_scalar_max(ptr %a, ptr %b, ptr %pass, i8 %mask, ptr %out) #2 {
  %x = load <8 x half>, ptr %a, align 2
  %y = load <8 x half>, ptr %b, align 2
  %p = load <8 x half>, ptr %pass, align 2
  %r = call <8 x half> @llvm.x86.avx512fp16.mask.max.sh.round(<8 x half> %x, <8 x half> %y, <8 x half> %p, i8 %mask, i32 8)
  store <8 x half> %r, ptr %out, align 2
  ret void
}

declare <8 x half> @llvm.x86.avx512fp16.mask.max.sh.round(<8 x half>, <8 x half>, <8 x half>, i8, i32 immarg)

; Both broadcasts use the same lane-zero insert.
define void @broadcast_widths(i16 %value, ptr %full, ptr %half) #2 {
  %lane = insertelement <32 x i16> poison, i16 %value, i32 0
  %wide = shufflevector <32 x i16> %lane, <32 x i16> poison, <32 x i32> zeroinitializer
  %narrow = shufflevector <32 x i16> %lane, <32 x i16> poison, <16 x i32> zeroinitializer
  store <32 x i16> %wide, ptr %full, align 2
  store <16 x i16> %narrow, ptr %half, align 2
  ret void
}

define float @reduce_min(ptr %a) #0 {
  %x = load <16 x float>, ptr %a, align 4
  %r = call float @llvm.vector.reduce.fmin.v16f32(<16 x float> %x)
  ret float %r
}

declare float @llvm.vector.reduce.fmin.v16f32(<16 x float>)
define void @half_to_wide(<8 x half> %in, ptr %out) {
  %wide = bitcast <8 x half> %in to <1 x i128>
  store <1 x i128> %wide, ptr %out, align 1
  ret void
}
define void @bfloat_to_wide(<8 x bfloat> %in, ptr %out) {
  %wide = bitcast <8 x bfloat> %in to <1 x i128>
  store <1 x i128> %wide, ptr %out, align 1
  ret void
}
