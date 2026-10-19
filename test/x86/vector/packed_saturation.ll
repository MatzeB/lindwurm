target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @sadd_sat_16i8_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %r = call <16 x i8> @llvm.sadd.sat.v16i8(<16 x i8> %x, <16 x i8> %y)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @ssub_sat_16i8_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %r = call <16 x i8> @llvm.ssub.sat.v16i8(<16 x i8> %x, <16 x i8> %y)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @uadd_sat_16i8_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %r = call <16 x i8> @llvm.uadd.sat.v16i8(<16 x i8> %x, <16 x i8> %y)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @usub_sat_16i8_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %r = call <16 x i8> @llvm.usub.sat.v16i8(<16 x i8> %x, <16 x i8> %y)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @sadd_sat_8i16_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = call <8 x i16> @llvm.sadd.sat.v8i16(<8 x i16> %x, <8 x i16> %y)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @ssub_sat_8i16_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = call <8 x i16> @llvm.ssub.sat.v8i16(<8 x i16> %x, <8 x i16> %y)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @uadd_sat_8i16_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = call <8 x i16> @llvm.uadd.sat.v8i16(<8 x i16> %x, <8 x i16> %y)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @usub_sat_8i16_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = call <8 x i16> @llvm.usub.sat.v8i16(<8 x i16> %x, <8 x i16> %y)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @sadd_sat_16i8_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %r = call <16 x i8> @llvm.sadd.sat.v16i8(<16 x i8> %x, <16 x i8> %y)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @ssub_sat_16i8_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %r = call <16 x i8> @llvm.ssub.sat.v16i8(<16 x i8> %x, <16 x i8> %y)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @uadd_sat_16i8_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %r = call <16 x i8> @llvm.uadd.sat.v16i8(<16 x i8> %x, <16 x i8> %y)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @usub_sat_16i8_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <16 x i8>, ptr %a, align 1
  %y = load <16 x i8>, ptr %b, align 1
  %r = call <16 x i8> @llvm.usub.sat.v16i8(<16 x i8> %x, <16 x i8> %y)
  store <16 x i8> %r, ptr %out, align 1
  ret void
}

define void @sadd_sat_8i16_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = call <8 x i16> @llvm.sadd.sat.v8i16(<8 x i16> %x, <8 x i16> %y)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @ssub_sat_8i16_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = call <8 x i16> @llvm.ssub.sat.v8i16(<8 x i16> %x, <8 x i16> %y)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @uadd_sat_8i16_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = call <8 x i16> @llvm.uadd.sat.v8i16(<8 x i16> %x, <8 x i16> %y)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @usub_sat_8i16_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %r = call <8 x i16> @llvm.usub.sat.v8i16(<8 x i16> %x, <8 x i16> %y)
  store <8 x i16> %r, ptr %out, align 1
  ret void
}

define void @sadd_sat_32i8_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <32 x i8>, ptr %a, align 1
  %y = load <32 x i8>, ptr %b, align 1
  %r = call <32 x i8> @llvm.sadd.sat.v32i8(<32 x i8> %x, <32 x i8> %y)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @ssub_sat_32i8_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <32 x i8>, ptr %a, align 1
  %y = load <32 x i8>, ptr %b, align 1
  %r = call <32 x i8> @llvm.ssub.sat.v32i8(<32 x i8> %x, <32 x i8> %y)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @uadd_sat_32i8_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <32 x i8>, ptr %a, align 1
  %y = load <32 x i8>, ptr %b, align 1
  %r = call <32 x i8> @llvm.uadd.sat.v32i8(<32 x i8> %x, <32 x i8> %y)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @usub_sat_32i8_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <32 x i8>, ptr %a, align 1
  %y = load <32 x i8>, ptr %b, align 1
  %r = call <32 x i8> @llvm.usub.sat.v32i8(<32 x i8> %x, <32 x i8> %y)
  store <32 x i8> %r, ptr %out, align 1
  ret void
}

define void @sadd_sat_16i16_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <16 x i16>, ptr %a, align 1
  %y = load <16 x i16>, ptr %b, align 1
  %r = call <16 x i16> @llvm.sadd.sat.v16i16(<16 x i16> %x, <16 x i16> %y)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @ssub_sat_16i16_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <16 x i16>, ptr %a, align 1
  %y = load <16 x i16>, ptr %b, align 1
  %r = call <16 x i16> @llvm.ssub.sat.v16i16(<16 x i16> %x, <16 x i16> %y)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @uadd_sat_16i16_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <16 x i16>, ptr %a, align 1
  %y = load <16 x i16>, ptr %b, align 1
  %r = call <16 x i16> @llvm.uadd.sat.v16i16(<16 x i16> %x, <16 x i16> %y)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @usub_sat_16i16_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <16 x i16>, ptr %a, align 1
  %y = load <16 x i16>, ptr %b, align 1
  %r = call <16 x i16> @llvm.usub.sat.v16i16(<16 x i16> %x, <16 x i16> %y)
  store <16 x i16> %r, ptr %out, align 1
  ret void
}

define void @sadd_sat_3i16_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <3 x i16>, ptr %a, align 1
  %y = load <3 x i16>, ptr %b, align 1
  %r = call <3 x i16> @llvm.sadd.sat.v3i16(<3 x i16> %x, <3 x i16> %y)
  store <3 x i16> %r, ptr %out, align 1
  ret void
}

define void @ssub_sat_3i16_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <3 x i16>, ptr %a, align 1
  %y = load <3 x i16>, ptr %b, align 1
  %r = call <3 x i16> @llvm.ssub.sat.v3i16(<3 x i16> %x, <3 x i16> %y)
  store <3 x i16> %r, ptr %out, align 1
  ret void
}

define void @uadd_sat_3i16_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <3 x i16>, ptr %a, align 1
  %y = load <3 x i16>, ptr %b, align 1
  %r = call <3 x i16> @llvm.uadd.sat.v3i16(<3 x i16> %x, <3 x i16> %y)
  store <3 x i16> %r, ptr %out, align 1
  ret void
}

define void @usub_sat_3i16_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <3 x i16>, ptr %a, align 1
  %y = load <3 x i16>, ptr %b, align 1
  %r = call <3 x i16> @llvm.usub.sat.v3i16(<3 x i16> %x, <3 x i16> %y)
  store <3 x i16> %r, ptr %out, align 1
  ret void
}

define void @sadd_sat_64i8_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %r = call <64 x i8> @llvm.sadd.sat.v64i8(<64 x i8> %x, <64 x i8> %y)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @ssub_sat_64i8_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %r = call <64 x i8> @llvm.ssub.sat.v64i8(<64 x i8> %x, <64 x i8> %y)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @uadd_sat_64i8_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %r = call <64 x i8> @llvm.uadd.sat.v64i8(<64 x i8> %x, <64 x i8> %y)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @usub_sat_64i8_1(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %r = call <64 x i8> @llvm.usub.sat.v64i8(<64 x i8> %x, <64 x i8> %y)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @sadd_sat_4i32_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %r = call <4 x i32> @llvm.sadd.sat.v4i32(<4 x i32> %x, <4 x i32> %y)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @ssub_sat_4i32_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %r = call <4 x i32> @llvm.ssub.sat.v4i32(<4 x i32> %x, <4 x i32> %y)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @uadd_sat_4i32_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %r = call <4 x i32> @llvm.uadd.sat.v4i32(<4 x i32> %x, <4 x i32> %y)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @usub_sat_4i32_0(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %r = call <4 x i32> @llvm.usub.sat.v4i32(<4 x i32> %x, <4 x i32> %y)
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

declare <16 x i16> @llvm.sadd.sat.v16i16(<16 x i16>, <16 x i16>)
declare <16 x i16> @llvm.ssub.sat.v16i16(<16 x i16>, <16 x i16>)
declare <16 x i16> @llvm.uadd.sat.v16i16(<16 x i16>, <16 x i16>)
declare <16 x i16> @llvm.usub.sat.v16i16(<16 x i16>, <16 x i16>)
declare <16 x i8> @llvm.sadd.sat.v16i8(<16 x i8>, <16 x i8>)
declare <16 x i8> @llvm.ssub.sat.v16i8(<16 x i8>, <16 x i8>)
declare <16 x i8> @llvm.uadd.sat.v16i8(<16 x i8>, <16 x i8>)
declare <16 x i8> @llvm.usub.sat.v16i8(<16 x i8>, <16 x i8>)
declare <3 x i16> @llvm.sadd.sat.v3i16(<3 x i16>, <3 x i16>)
declare <3 x i16> @llvm.ssub.sat.v3i16(<3 x i16>, <3 x i16>)
declare <3 x i16> @llvm.uadd.sat.v3i16(<3 x i16>, <3 x i16>)
declare <3 x i16> @llvm.usub.sat.v3i16(<3 x i16>, <3 x i16>)
declare <32 x i8> @llvm.sadd.sat.v32i8(<32 x i8>, <32 x i8>)
declare <32 x i8> @llvm.ssub.sat.v32i8(<32 x i8>, <32 x i8>)
declare <32 x i8> @llvm.uadd.sat.v32i8(<32 x i8>, <32 x i8>)
declare <32 x i8> @llvm.usub.sat.v32i8(<32 x i8>, <32 x i8>)
declare <4 x i32> @llvm.sadd.sat.v4i32(<4 x i32>, <4 x i32>)
declare <4 x i32> @llvm.ssub.sat.v4i32(<4 x i32>, <4 x i32>)
declare <4 x i32> @llvm.uadd.sat.v4i32(<4 x i32>, <4 x i32>)
declare <4 x i32> @llvm.usub.sat.v4i32(<4 x i32>, <4 x i32>)
declare <64 x i8> @llvm.sadd.sat.v64i8(<64 x i8>, <64 x i8>)
declare <64 x i8> @llvm.ssub.sat.v64i8(<64 x i8>, <64 x i8>)
declare <64 x i8> @llvm.uadd.sat.v64i8(<64 x i8>, <64 x i8>)
declare <64 x i8> @llvm.usub.sat.v64i8(<64 x i8>, <64 x i8>)
declare <8 x i16> @llvm.sadd.sat.v8i16(<8 x i16>, <8 x i16>)
declare <8 x i16> @llvm.ssub.sat.v8i16(<8 x i16>, <8 x i16>)
declare <8 x i16> @llvm.uadd.sat.v8i16(<8 x i16>, <8 x i16>)
declare <8 x i16> @llvm.usub.sat.v8i16(<8 x i16>, <8 x i16>)

attributes #0 = { "target-features"="+sse2,-sse4.1,-avx,-avx2" }
attributes #1 = { "target-features"="+avx2" }
