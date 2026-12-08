; 512-bit AES rounds and ternary logic with AVX-512F and VAES but without
; AVX-512VL, as libaegis's aegis128x4 and aegis256x4 for -march=haswell
; plus AVX-512. Whole, the rounds are VAES's ZMM forms. A byte add, which
; has no ZMM form without AVX-512BW, gives a graph YMM pieces: the rounds
; split into YMM halves, and the ternary logic, which has no YMM form
; without VL, becomes the and, or and xor of its truth table.
; wide_no_vl_check.ll calls them.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64>, <8 x i64>, <8 x i64>, i32 immarg)
declare <16 x i32> @llvm.x86.avx512.pternlog.d.512(<16 x i32>, <16 x i32>, <16 x i32>, i32 immarg)
declare <8 x i64> @llvm.x86.aesni.aesenc.512(<8 x i64>, <8 x i64>)
declare <8 x i64> @llvm.x86.aesni.aesenclast.512(<8 x i64>, <8 x i64>)
declare <8 x i64> @llvm.x86.aesni.aesdec.512(<8 x i64>, <8 x i64>)
declare <8 x i64> @llvm.x86.aesni.aesdeclast.512(<8 x i64>, <8 x i64>)

; aesdeclast(aesdec(aesenclast(aesenc(s, k), k), k), k), in ZMM registers.
define void @aes_rounds(ptr %out, ptr %state, ptr %key) #0 {
  %s = load <8 x i64>, ptr %state, align 1
  %k = load <8 x i64>, ptr %key, align 1
  %r0 = call <8 x i64> @llvm.x86.aesni.aesenc.512(<8 x i64> %s, <8 x i64> %k)
  %r1 = call <8 x i64> @llvm.x86.aesni.aesenclast.512(<8 x i64> %r0, <8 x i64> %k)
  %r2 = call <8 x i64> @llvm.x86.aesni.aesdec.512(<8 x i64> %r1, <8 x i64> %k)
  %r3 = call <8 x i64> @llvm.x86.aesni.aesdeclast.512(<8 x i64> %r2, <8 x i64> %k)
  store <8 x i64> %r3, ptr %out, align 1
  ret void
}

; The same rounds, then 1 added to each byte: in YMM halves.
define void @aes_rounds_bytes(ptr %out, ptr %state, ptr %key) #0 {
  %s = load <8 x i64>, ptr %state, align 1
  %k = load <8 x i64>, ptr %key, align 1
  %r0 = call <8 x i64> @llvm.x86.aesni.aesenc.512(<8 x i64> %s, <8 x i64> %k)
  %r1 = call <8 x i64> @llvm.x86.aesni.aesenclast.512(<8 x i64> %r0, <8 x i64> %k)
  %r2 = call <8 x i64> @llvm.x86.aesni.aesdec.512(<8 x i64> %r1, <8 x i64> %k)
  %r3 = call <8 x i64> @llvm.x86.aesni.aesdeclast.512(<8 x i64> %r2, <8 x i64> %k)
  %b = bitcast <8 x i64> %r3 to <64 x i8>
  %c = add <64 x i8> %b, splat (i8 1)
  store <64 x i8> %c, ptr %out, align 1
  ret void
}

; Ternary logic 0xd8 of dword lanes whole: VPTERNLOGD on ZMM registers.
define void @ternlog_d(ptr %out, ptr %first, ptr %second, ptr %third) #0 {
  %a = load <16 x i32>, ptr %first, align 1
  %b = load <16 x i32>, ptr %second, align 1
  %c = load <16 x i32>, ptr %third, align 1
  %r = call <16 x i32> @llvm.x86.avx512.pternlog.d.512(<16 x i32> %a, <16 x i32> %b, <16 x i32> %c, i32 216)
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

; Each table of qword lanes, then 1 added to each byte: expanded.
define void @ternlog_bytes_96(ptr %out, ptr %first, ptr %second, ptr %third) #0 {
  %a = load <8 x i64>, ptr %first, align 1
  %b = load <8 x i64>, ptr %second, align 1
  %c = load <8 x i64>, ptr %third, align 1
  %r = call <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64> %a, <8 x i64> %b, <8 x i64> %c, i32 150)
  %x = bitcast <8 x i64> %r to <64 x i8>
  %y = add <64 x i8> %x, splat (i8 1)
  store <64 x i8> %y, ptr %out, align 1
  ret void
}

define void @ternlog_bytes_ca(ptr %out, ptr %first, ptr %second, ptr %third) #0 {
  %a = load <8 x i64>, ptr %first, align 1
  %b = load <8 x i64>, ptr %second, align 1
  %c = load <8 x i64>, ptr %third, align 1
  %r = call <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64> %a, <8 x i64> %b, <8 x i64> %c, i32 202)
  %x = bitcast <8 x i64> %r to <64 x i8>
  %y = add <64 x i8> %x, splat (i8 1)
  store <64 x i8> %y, ptr %out, align 1
  ret void
}

define void @ternlog_bytes_e8(ptr %out, ptr %first, ptr %second, ptr %third) #0 {
  %a = load <8 x i64>, ptr %first, align 1
  %b = load <8 x i64>, ptr %second, align 1
  %c = load <8 x i64>, ptr %third, align 1
  %r = call <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64> %a, <8 x i64> %b, <8 x i64> %c, i32 232)
  %x = bitcast <8 x i64> %r to <64 x i8>
  %y = add <64 x i8> %x, splat (i8 1)
  store <64 x i8> %y, ptr %out, align 1
  ret void
}

define void @ternlog_bytes_01(ptr %out, ptr %first, ptr %second, ptr %third) #0 {
  %a = load <8 x i64>, ptr %first, align 1
  %b = load <8 x i64>, ptr %second, align 1
  %c = load <8 x i64>, ptr %third, align 1
  %r = call <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64> %a, <8 x i64> %b, <8 x i64> %c, i32 1)
  %x = bitcast <8 x i64> %r to <64 x i8>
  %y = add <64 x i8> %x, splat (i8 1)
  store <64 x i8> %y, ptr %out, align 1
  ret void
}

define void @ternlog_bytes_2b(ptr %out, ptr %first, ptr %second, ptr %third) #0 {
  %a = load <8 x i64>, ptr %first, align 1
  %b = load <8 x i64>, ptr %second, align 1
  %c = load <8 x i64>, ptr %third, align 1
  %r = call <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64> %a, <8 x i64> %b, <8 x i64> %c, i32 43)
  %x = bitcast <8 x i64> %r to <64 x i8>
  %y = add <64 x i8> %x, splat (i8 1)
  store <64 x i8> %y, ptr %out, align 1
  ret void
}

define void @ternlog_bytes_6a(ptr %out, ptr %first, ptr %second, ptr %third) #0 {
  %a = load <8 x i64>, ptr %first, align 1
  %b = load <8 x i64>, ptr %second, align 1
  %c = load <8 x i64>, ptr %third, align 1
  %r = call <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64> %a, <8 x i64> %b, <8 x i64> %c, i32 106)
  %x = bitcast <8 x i64> %r to <64 x i8>
  %y = add <64 x i8> %x, splat (i8 1)
  store <64 x i8> %y, ptr %out, align 1
  ret void
}

define void @ternlog_bytes_ff(ptr %out, ptr %first, ptr %second, ptr %third) #0 {
  %a = load <8 x i64>, ptr %first, align 1
  %b = load <8 x i64>, ptr %second, align 1
  %c = load <8 x i64>, ptr %third, align 1
  %r = call <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64> %a, <8 x i64> %b, <8 x i64> %c, i32 255)
  %x = bitcast <8 x i64> %r to <64 x i8>
  %y = add <64 x i8> %x, splat (i8 1)
  store <64 x i8> %y, ptr %out, align 1
  ret void
}

attributes #0 = { "target-cpu"="haswell" "target-features"="+avx,+avx2,+aes,+avx512f,+vaes" }
