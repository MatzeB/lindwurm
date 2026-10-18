;; Integer extensions widening 4 and 8 times: from a load each 64- or
;; 32-bit chunk loads on its own into pmovsx/pmovzx; from a computed vector
;; piece mode takes quarters and eighths out of YMM registers. Each function
;; per feature level; widen_check.ll runs them against scalar extensions.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @sext_v16i16_i64_avx2(ptr %s, ptr %d) #0 {
  %a = load <16 x i16>, ptr %s, align 1
  %w = sext <16 x i16> %a to <16 x i64>
  store <16 x i64> %w, ptr %d, align 1
  ret void
}

define void @zext_v16i16_i64_avx2(ptr %s, ptr %d) #0 {
  %a = load <16 x i16>, ptr %s, align 1
  %w = zext <16 x i16> %a to <16 x i64>
  store <16 x i64> %w, ptr %d, align 1
  ret void
}

define void @sext_v8i16_i64_avx2(ptr %s, ptr %d) #0 {
  %a = load <8 x i16>, ptr %s, align 1
  %w = sext <8 x i16> %a to <8 x i64>
  store <8 x i64> %w, ptr %d, align 1
  ret void
}

define void @sext_v32i8_i32_avx2(ptr %s, ptr %d) #0 {
  %a = load <32 x i8>, ptr %s, align 1
  %w = sext <32 x i8> %a to <32 x i32>
  store <32 x i32> %w, ptr %d, align 1
  ret void
}

define void @zext_v32i8_i64_avx2(ptr %s, ptr %d) #0 {
  %a = load <32 x i8>, ptr %s, align 1
  %w = zext <32 x i8> %a to <32 x i64>
  store <32 x i64> %w, ptr %d, align 1
  ret void
}

define void @sext_v16i16_i32_avx2(ptr %s, ptr %d) #0 {
  %a = load <16 x i16>, ptr %s, align 1
  %w = sext <16 x i16> %a to <16 x i32>
  store <16 x i32> %w, ptr %d, align 1
  ret void
}

define void @zext_add_v16i16_i64_avx2(ptr %s, ptr %d) #0 {
  %a = load <16 x i16>, ptr %s, align 1
  %b = add <16 x i16> %a, %a
  %w = zext <16 x i16> %b to <16 x i64>
  store <16 x i64> %w, ptr %d, align 1
  ret void
}

define void @sext_add_v32i8_i64_avx2(ptr %s, ptr %d) #0 {
  %a = load <32 x i8>, ptr %s, align 1
  %b = add <32 x i8> %a, %a
  %w = sext <32 x i8> %b to <32 x i64>
  store <32 x i64> %w, ptr %d, align 1
  ret void
}

define void @both_v16i16_i64_avx2(ptr %s, ptr %d, ptr %e) #0 {
  %a = load <16 x i16>, ptr %s, align 2
  %w = sext <16 x i16> %a to <16 x i64>
  %z = zext <16 x i16> %a to <16 x i64>
  store <16 x i64> %w, ptr %d, align 8
  store <16 x i64> %z, ptr %e, align 8
  ret void
}

; The load stays whole for the store that copies it; the extension reads
; its chunks out of the register.
define void @copy_v16i16_i64_avx2(ptr %s, ptr %d, ptr %e) #0 {
  %a = load <16 x i16>, ptr %s, align 2
  %w = sext <16 x i16> %a to <16 x i64>
  store <16 x i64> %w, ptr %d, align 8
  store <16 x i16> %a, ptr %e, align 2
  ret void
}

; GSM's long-term predictor: 40 products of words summed as longs.
define i64 @dot40_avx2(ptr %wt, ptr %dp) #0 {
  %a = load <32 x i16>, ptr %wt, align 2
  %b = load <32 x i16>, ptr %dp, align 2
  %sa = sext <32 x i16> %a to <32 x i64>
  %sb = sext <32 x i16> %b to <32 x i64>
  %m = mul nsw <32 x i64> %sa, %sb
  %r = call i64 @llvm.vector.reduce.add.v32i64(<32 x i64> %m)
  %wt8 = getelementptr inbounds i8, ptr %wt, i64 64
  %dp8 = getelementptr inbounds i8, ptr %dp, i64 64
  %c = load <8 x i16>, ptr %wt8, align 2
  %d = load <8 x i16>, ptr %dp8, align 2
  %sc = sext <8 x i16> %c to <8 x i64>
  %sd = sext <8 x i16> %d to <8 x i64>
  %n = mul nsw <8 x i64> %sc, %sd
  %q = call i64 @llvm.vector.reduce.add.v8i64(<8 x i64> %n)
  %t = add i64 %r, %q
  ret i64 %t
}

define void @sext_v16i16_i64_sse41(ptr %s, ptr %d) #1 {
  %a = load <16 x i16>, ptr %s, align 1
  %w = sext <16 x i16> %a to <16 x i64>
  store <16 x i64> %w, ptr %d, align 1
  ret void
}

define void @zext_v16i16_i64_sse41(ptr %s, ptr %d) #1 {
  %a = load <16 x i16>, ptr %s, align 1
  %w = zext <16 x i16> %a to <16 x i64>
  store <16 x i64> %w, ptr %d, align 1
  ret void
}

define void @sext_v8i16_i64_sse41(ptr %s, ptr %d) #1 {
  %a = load <8 x i16>, ptr %s, align 1
  %w = sext <8 x i16> %a to <8 x i64>
  store <8 x i64> %w, ptr %d, align 1
  ret void
}

define void @sext_v32i8_i32_sse41(ptr %s, ptr %d) #1 {
  %a = load <32 x i8>, ptr %s, align 1
  %w = sext <32 x i8> %a to <32 x i32>
  store <32 x i32> %w, ptr %d, align 1
  ret void
}

define void @zext_v32i8_i64_sse41(ptr %s, ptr %d) #1 {
  %a = load <32 x i8>, ptr %s, align 1
  %w = zext <32 x i8> %a to <32 x i64>
  store <32 x i64> %w, ptr %d, align 1
  ret void
}

define void @sext_v16i16_i32_sse41(ptr %s, ptr %d) #1 {
  %a = load <16 x i16>, ptr %s, align 1
  %w = sext <16 x i16> %a to <16 x i32>
  store <16 x i32> %w, ptr %d, align 1
  ret void
}

define void @zext_add_v16i16_i64_sse41(ptr %s, ptr %d) #1 {
  %a = load <16 x i16>, ptr %s, align 1
  %b = add <16 x i16> %a, %a
  %w = zext <16 x i16> %b to <16 x i64>
  store <16 x i64> %w, ptr %d, align 1
  ret void
}

define void @sext_add_v32i8_i64_sse41(ptr %s, ptr %d) #1 {
  %a = load <32 x i8>, ptr %s, align 1
  %b = add <32 x i8> %a, %a
  %w = sext <32 x i8> %b to <32 x i64>
  store <32 x i64> %w, ptr %d, align 1
  ret void
}

define void @both_v16i16_i64_sse41(ptr %s, ptr %d, ptr %e) #1 {
  %a = load <16 x i16>, ptr %s, align 2
  %w = sext <16 x i16> %a to <16 x i64>
  %z = zext <16 x i16> %a to <16 x i64>
  store <16 x i64> %w, ptr %d, align 8
  store <16 x i64> %z, ptr %e, align 8
  ret void
}

; The load stays whole for the store that copies it; the extension reads
; its chunks out of the register.
define void @copy_v16i16_i64_sse41(ptr %s, ptr %d, ptr %e) #1 {
  %a = load <16 x i16>, ptr %s, align 2
  %w = sext <16 x i16> %a to <16 x i64>
  store <16 x i64> %w, ptr %d, align 8
  store <16 x i16> %a, ptr %e, align 2
  ret void
}

; GSM's long-term predictor: 40 products of words summed as longs.
define i64 @dot40_sse41(ptr %wt, ptr %dp) #1 {
  %a = load <32 x i16>, ptr %wt, align 2
  %b = load <32 x i16>, ptr %dp, align 2
  %sa = sext <32 x i16> %a to <32 x i64>
  %sb = sext <32 x i16> %b to <32 x i64>
  %m = mul nsw <32 x i64> %sa, %sb
  %r = call i64 @llvm.vector.reduce.add.v32i64(<32 x i64> %m)
  %wt8 = getelementptr inbounds i8, ptr %wt, i64 64
  %dp8 = getelementptr inbounds i8, ptr %dp, i64 64
  %c = load <8 x i16>, ptr %wt8, align 2
  %d = load <8 x i16>, ptr %dp8, align 2
  %sc = sext <8 x i16> %c to <8 x i64>
  %sd = sext <8 x i16> %d to <8 x i64>
  %n = mul nsw <8 x i64> %sc, %sd
  %q = call i64 @llvm.vector.reduce.add.v8i64(<8 x i64> %n)
  %t = add i64 %r, %q
  ret i64 %t
}

define void @sext_v16i16_i64_sse2(ptr %s, ptr %d) #2 {
  %a = load <16 x i16>, ptr %s, align 1
  %w = sext <16 x i16> %a to <16 x i64>
  store <16 x i64> %w, ptr %d, align 1
  ret void
}

define void @zext_v16i16_i64_sse2(ptr %s, ptr %d) #2 {
  %a = load <16 x i16>, ptr %s, align 1
  %w = zext <16 x i16> %a to <16 x i64>
  store <16 x i64> %w, ptr %d, align 1
  ret void
}

define void @sext_v8i16_i64_sse2(ptr %s, ptr %d) #2 {
  %a = load <8 x i16>, ptr %s, align 1
  %w = sext <8 x i16> %a to <8 x i64>
  store <8 x i64> %w, ptr %d, align 1
  ret void
}

define void @sext_v32i8_i32_sse2(ptr %s, ptr %d) #2 {
  %a = load <32 x i8>, ptr %s, align 1
  %w = sext <32 x i8> %a to <32 x i32>
  store <32 x i32> %w, ptr %d, align 1
  ret void
}

define void @zext_v32i8_i64_sse2(ptr %s, ptr %d) #2 {
  %a = load <32 x i8>, ptr %s, align 1
  %w = zext <32 x i8> %a to <32 x i64>
  store <32 x i64> %w, ptr %d, align 1
  ret void
}

define void @sext_v16i16_i32_sse2(ptr %s, ptr %d) #2 {
  %a = load <16 x i16>, ptr %s, align 1
  %w = sext <16 x i16> %a to <16 x i32>
  store <16 x i32> %w, ptr %d, align 1
  ret void
}

define void @zext_add_v16i16_i64_sse2(ptr %s, ptr %d) #2 {
  %a = load <16 x i16>, ptr %s, align 1
  %b = add <16 x i16> %a, %a
  %w = zext <16 x i16> %b to <16 x i64>
  store <16 x i64> %w, ptr %d, align 1
  ret void
}

define void @sext_add_v32i8_i64_sse2(ptr %s, ptr %d) #2 {
  %a = load <32 x i8>, ptr %s, align 1
  %b = add <32 x i8> %a, %a
  %w = sext <32 x i8> %b to <32 x i64>
  store <32 x i64> %w, ptr %d, align 1
  ret void
}

define void @both_v16i16_i64_sse2(ptr %s, ptr %d, ptr %e) #2 {
  %a = load <16 x i16>, ptr %s, align 2
  %w = sext <16 x i16> %a to <16 x i64>
  %z = zext <16 x i16> %a to <16 x i64>
  store <16 x i64> %w, ptr %d, align 8
  store <16 x i64> %z, ptr %e, align 8
  ret void
}

; The load stays whole for the store that copies it; the extension reads
; its chunks out of the register.
define void @copy_v16i16_i64_sse2(ptr %s, ptr %d, ptr %e) #2 {
  %a = load <16 x i16>, ptr %s, align 2
  %w = sext <16 x i16> %a to <16 x i64>
  store <16 x i64> %w, ptr %d, align 8
  store <16 x i16> %a, ptr %e, align 2
  ret void
}

; GSM's long-term predictor: 40 products of words summed as longs.
define i64 @dot40_sse2(ptr %wt, ptr %dp) #2 {
  %a = load <32 x i16>, ptr %wt, align 2
  %b = load <32 x i16>, ptr %dp, align 2
  %sa = sext <32 x i16> %a to <32 x i64>
  %sb = sext <32 x i16> %b to <32 x i64>
  %m = mul nsw <32 x i64> %sa, %sb
  %r = call i64 @llvm.vector.reduce.add.v32i64(<32 x i64> %m)
  %wt8 = getelementptr inbounds i8, ptr %wt, i64 64
  %dp8 = getelementptr inbounds i8, ptr %dp, i64 64
  %c = load <8 x i16>, ptr %wt8, align 2
  %d = load <8 x i16>, ptr %dp8, align 2
  %sc = sext <8 x i16> %c to <8 x i64>
  %sd = sext <8 x i16> %d to <8 x i64>
  %n = mul nsw <8 x i64> %sc, %sd
  %q = call i64 @llvm.vector.reduce.add.v8i64(<8 x i64> %n)
  %t = add i64 %r, %q
  ret i64 %t
}

declare i64 @llvm.vector.reduce.add.v32i64(<32 x i64>)
declare i64 @llvm.vector.reduce.add.v8i64(<8 x i64>)

attributes #0 = { nounwind "target-features"="+avx2" }
attributes #1 = { nounwind "target-features"="+sse4.1" }
attributes #2 = { nounwind "target-features"="+sse2" }
