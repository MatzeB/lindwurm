; The AVX-512 intrinsics and shapes of openzl's pivco kernels, which keep
; their functions on ZMM registers: unsigned-byte multiply-add, byte and
; dword permutes (the table load folded), multishift, masked truncating
; stores, and a dword repeated at the bottom of every 128-bit lane. A mask
; made of the bits of an i16 reaches a masked byte load as one `kmovw`.
; AVX-512 is on per function in a Haswell module, as in openzl.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @pmaddubsw(ptr %out, ptr %a, ptr %b) #0 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %r = call <32 x i16> @llvm.x86.avx512.pmaddubs.w.512(<64 x i8> %x, <64 x i8> %y)
  store <32 x i16> %r, ptr %out, align 1
  ret void
}

; Times `%c`, a byte multiply, which has no ZMM form: two YMM halves.
define void @pmaddubsw_narrow(ptr %out, ptr %a, ptr %b, ptr %c) #0 {
  %x = load <64 x i8>, ptr %a, align 1
  %y = load <64 x i8>, ptr %b, align 1
  %z = load <64 x i8>, ptr %c, align 1
  %r = call <32 x i16> @llvm.x86.avx512.pmaddubs.w.512(<64 x i8> %x, <64 x i8> %y)
  %w = bitcast <32 x i16> %r to <64 x i8>
  %m = mul <64 x i8> %w, %z
  store <64 x i8> %m, ptr %out, align 1
  ret void
}

define void @permb(ptr %out, ptr %table, ptr %indices) #0 {
  %t = load <64 x i8>, ptr %table, align 1
  %i = load <64 x i8>, ptr %indices, align 1
  %r = call <64 x i8> @llvm.x86.avx512.permvar.qi.512(<64 x i8> %t, <64 x i8> %i)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @permd(ptr %out, ptr %table, ptr %indices) #0 {
  %t = load <16 x i32>, ptr %table, align 1
  %i = load <16 x i32>, ptr %indices, align 1
  %r = call <16 x i32> @llvm.x86.avx512.permvar.si.512(<16 x i32> %t, <16 x i32> %i)
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

define void @permpd(ptr %out, ptr %table, ptr %indices) #0 {
  %t = load <8 x double>, ptr %table, align 1
  %i = load <8 x i64>, ptr %indices, align 1
  %r = call <8 x double> @llvm.x86.avx512.permvar.df.512(<8 x double> %t, <8 x i64> %i)
  store <8 x double> %r, ptr %out, align 1
  ret void
}

define void @multishift(ptr %out, ptr %control, ptr %data) #0 {
  %c = load <64 x i8>, ptr %control, align 1
  %d = load <64 x i8>, ptr %data, align 1
  %r = call <64 x i8> @llvm.x86.avx512.pmultishift.qb.512(<64 x i8> %c, <64 x i8> %d)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @pmovdb(ptr %out, ptr %a, i16 %mask) #0 {
  %x = load <16 x i32>, ptr %a, align 1
  call void @llvm.x86.avx512.mask.pmov.db.mem.512(ptr %out, <16 x i32> %x, i16 %mask)
  ret void
}

define void @pmovwb(ptr %out, ptr %a, i32 %mask) #0 {
  %x = load <32 x i16>, ptr %a, align 1
  call void @llvm.x86.avx512.mask.pmov.wb.mem.512(ptr %out, <32 x i16> %x, i32 %mask)
  ret void
}

define void @pmovsqd(ptr %out, ptr %a, i8 %mask) #0 {
  %x = load <8 x i64>, ptr %a, align 1
  call void @llvm.x86.avx512.mask.pmovs.qd.mem.512(ptr %out, <8 x i64> %x, i8 %mask)
  ret void
}

; All lanes: the unmasked store.
define void @pmovusdw(ptr %out, ptr %a) #0 {
  %x = load <16 x i32>, ptr %a, align 1
  call void @llvm.x86.avx512.mask.pmovus.dw.mem.512(ptr %out, <16 x i32> %x, i16 -1)
  ret void
}

; The dword at `%p` in the bottom of every 128-bit lane, the rest poison:
; `vpbroadcastd` of the load.
define void @dword_lanes(ptr %out, ptr %p, ptr %indices) #0 {
  %b = load <4 x i8>, ptr %p, align 1
  %s = shufflevector <4 x i8> %b, <4 x i8> poison, <64 x i32> <i32 0, i32 1, i32 2, i32 3, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 0, i32 1, i32 2, i32 3, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 0, i32 1, i32 2, i32 3, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 0, i32 1, i32 2, i32 3, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison, i32 poison>
  %i = load <64 x i8>, ptr %indices, align 1
  %r = call <64 x i8> @llvm.x86.avx512.permvar.qi.512(<64 x i8> %s, <64 x i8> %i)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

; The bytes of `%p` whose bit of `%mask` is set, zeros elsewhere.
define void @masked_bytes(ptr %out, ptr %p, i16 %mask) #0 {
  %k = bitcast i16 %mask to <16 x i1>
  %v = call <16 x i8> @llvm.masked.load.v16i8.p0(ptr align 1 %p, <16 x i1> %k, <16 x i8> zeroinitializer)
  store <16 x i8> %v, ptr %out, align 1
  ret void
}

declare <32 x i16> @llvm.x86.avx512.pmaddubs.w.512(<64 x i8>, <64 x i8>)
declare <64 x i8> @llvm.x86.avx512.permvar.qi.512(<64 x i8>, <64 x i8>)
declare <16 x i32> @llvm.x86.avx512.permvar.si.512(<16 x i32>, <16 x i32>)
declare <8 x double> @llvm.x86.avx512.permvar.df.512(<8 x double>, <8 x i64>)
declare <64 x i8> @llvm.x86.avx512.pmultishift.qb.512(<64 x i8>, <64 x i8>)
declare void @llvm.x86.avx512.mask.pmov.db.mem.512(ptr, <16 x i32>, i16)
declare void @llvm.x86.avx512.mask.pmov.wb.mem.512(ptr, <32 x i16>, i32)
declare void @llvm.x86.avx512.mask.pmovs.qd.mem.512(ptr, <8 x i64>, i8)
declare void @llvm.x86.avx512.mask.pmovus.dw.mem.512(ptr, <16 x i32>, i16)
declare <16 x i8> @llvm.masked.load.v16i8.p0(ptr, <16 x i1>, <16 x i8>)

attributes #0 = { nounwind "min-legal-vector-width"="512" "target-cpu"="haswell" "target-features"="+avx,+avx2,+avx512bw,+avx512dq,+avx512f,+avx512vbmi,+avx512vl,+bmi,+bmi2,+fma,+sse4.2" }
