; Arithmetic with an overflow flag on vectors: sums and differences as the
; vector operation and a compare, products of lanes up to 32 bits in twice the
; width, wider lanes the scalar intrinsic each. The flags are stored as bytes.
; Word products are pmulhw/pmulhuw and pmullw, in YMM registers with AVX2.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare { <8 x i64>, <8 x i1> } @llvm.umul.with.overflow.v8i64(<8 x i64>, <8 x i64>)
define void @umul_v8i64(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <8 x i64>, ptr %pa, align 1
  %b = load <8 x i64>, ptr %pb, align 1
  %pair = call { <8 x i64>, <8 x i1> } @llvm.umul.with.overflow.v8i64(<8 x i64> %a, <8 x i64> %b)
  %r = extractvalue { <8 x i64>, <8 x i1> } %pair, 0
  store <8 x i64> %r, ptr %out, align 1
  %o = extractvalue { <8 x i64>, <8 x i1> } %pair, 1
  %bytes = zext <8 x i1> %o to <8 x i8>
  store <8 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <2 x i64>, <2 x i1> } @llvm.smul.with.overflow.v2i64(<2 x i64>, <2 x i64>)
define void @smul_v2i64(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <2 x i64>, ptr %pa, align 1
  %b = load <2 x i64>, ptr %pb, align 1
  %pair = call { <2 x i64>, <2 x i1> } @llvm.smul.with.overflow.v2i64(<2 x i64> %a, <2 x i64> %b)
  %r = extractvalue { <2 x i64>, <2 x i1> } %pair, 0
  store <2 x i64> %r, ptr %out, align 1
  %o = extractvalue { <2 x i64>, <2 x i1> } %pair, 1
  %bytes = zext <2 x i1> %o to <2 x i8>
  store <2 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <2 x i64>, <2 x i1> } @llvm.uadd.with.overflow.v2i64(<2 x i64>, <2 x i64>)
define void @uadd_v2i64(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <2 x i64>, ptr %pa, align 1
  %b = load <2 x i64>, ptr %pb, align 1
  %pair = call { <2 x i64>, <2 x i1> } @llvm.uadd.with.overflow.v2i64(<2 x i64> %a, <2 x i64> %b)
  %r = extractvalue { <2 x i64>, <2 x i1> } %pair, 0
  store <2 x i64> %r, ptr %out, align 1
  %o = extractvalue { <2 x i64>, <2 x i1> } %pair, 1
  %bytes = zext <2 x i1> %o to <2 x i8>
  store <2 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <2 x i64>, <2 x i1> } @llvm.usub.with.overflow.v2i64(<2 x i64>, <2 x i64>)
define void @usub_v2i64(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <2 x i64>, ptr %pa, align 1
  %b = load <2 x i64>, ptr %pb, align 1
  %pair = call { <2 x i64>, <2 x i1> } @llvm.usub.with.overflow.v2i64(<2 x i64> %a, <2 x i64> %b)
  %r = extractvalue { <2 x i64>, <2 x i1> } %pair, 0
  store <2 x i64> %r, ptr %out, align 1
  %o = extractvalue { <2 x i64>, <2 x i1> } %pair, 1
  %bytes = zext <2 x i1> %o to <2 x i8>
  store <2 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <2 x i64>, <2 x i1> } @llvm.sadd.with.overflow.v2i64(<2 x i64>, <2 x i64>)
define void @sadd_v2i64(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <2 x i64>, ptr %pa, align 1
  %b = load <2 x i64>, ptr %pb, align 1
  %pair = call { <2 x i64>, <2 x i1> } @llvm.sadd.with.overflow.v2i64(<2 x i64> %a, <2 x i64> %b)
  %r = extractvalue { <2 x i64>, <2 x i1> } %pair, 0
  store <2 x i64> %r, ptr %out, align 1
  %o = extractvalue { <2 x i64>, <2 x i1> } %pair, 1
  %bytes = zext <2 x i1> %o to <2 x i8>
  store <2 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <2 x i64>, <2 x i1> } @llvm.ssub.with.overflow.v2i64(<2 x i64>, <2 x i64>)
define void @ssub_v2i64(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <2 x i64>, ptr %pa, align 1
  %b = load <2 x i64>, ptr %pb, align 1
  %pair = call { <2 x i64>, <2 x i1> } @llvm.ssub.with.overflow.v2i64(<2 x i64> %a, <2 x i64> %b)
  %r = extractvalue { <2 x i64>, <2 x i1> } %pair, 0
  store <2 x i64> %r, ptr %out, align 1
  %o = extractvalue { <2 x i64>, <2 x i1> } %pair, 1
  %bytes = zext <2 x i1> %o to <2 x i8>
  store <2 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <4 x i32>, <4 x i1> } @llvm.uadd.with.overflow.v4i32(<4 x i32>, <4 x i32>)
define void @uadd_v4i32(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <4 x i32>, ptr %pa, align 1
  %b = load <4 x i32>, ptr %pb, align 1
  %pair = call { <4 x i32>, <4 x i1> } @llvm.uadd.with.overflow.v4i32(<4 x i32> %a, <4 x i32> %b)
  %r = extractvalue { <4 x i32>, <4 x i1> } %pair, 0
  store <4 x i32> %r, ptr %out, align 1
  %o = extractvalue { <4 x i32>, <4 x i1> } %pair, 1
  %bytes = zext <4 x i1> %o to <4 x i8>
  store <4 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <4 x i32>, <4 x i1> } @llvm.usub.with.overflow.v4i32(<4 x i32>, <4 x i32>)
define void @usub_v4i32(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <4 x i32>, ptr %pa, align 1
  %b = load <4 x i32>, ptr %pb, align 1
  %pair = call { <4 x i32>, <4 x i1> } @llvm.usub.with.overflow.v4i32(<4 x i32> %a, <4 x i32> %b)
  %r = extractvalue { <4 x i32>, <4 x i1> } %pair, 0
  store <4 x i32> %r, ptr %out, align 1
  %o = extractvalue { <4 x i32>, <4 x i1> } %pair, 1
  %bytes = zext <4 x i1> %o to <4 x i8>
  store <4 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <4 x i32>, <4 x i1> } @llvm.sadd.with.overflow.v4i32(<4 x i32>, <4 x i32>)
define void @sadd_v4i32(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <4 x i32>, ptr %pa, align 1
  %b = load <4 x i32>, ptr %pb, align 1
  %pair = call { <4 x i32>, <4 x i1> } @llvm.sadd.with.overflow.v4i32(<4 x i32> %a, <4 x i32> %b)
  %r = extractvalue { <4 x i32>, <4 x i1> } %pair, 0
  store <4 x i32> %r, ptr %out, align 1
  %o = extractvalue { <4 x i32>, <4 x i1> } %pair, 1
  %bytes = zext <4 x i1> %o to <4 x i8>
  store <4 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <4 x i32>, <4 x i1> } @llvm.ssub.with.overflow.v4i32(<4 x i32>, <4 x i32>)
define void @ssub_v4i32(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <4 x i32>, ptr %pa, align 1
  %b = load <4 x i32>, ptr %pb, align 1
  %pair = call { <4 x i32>, <4 x i1> } @llvm.ssub.with.overflow.v4i32(<4 x i32> %a, <4 x i32> %b)
  %r = extractvalue { <4 x i32>, <4 x i1> } %pair, 0
  store <4 x i32> %r, ptr %out, align 1
  %o = extractvalue { <4 x i32>, <4 x i1> } %pair, 1
  %bytes = zext <4 x i1> %o to <4 x i8>
  store <4 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <4 x i32>, <4 x i1> } @llvm.umul.with.overflow.v4i32(<4 x i32>, <4 x i32>)
define void @umul_v4i32(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <4 x i32>, ptr %pa, align 1
  %b = load <4 x i32>, ptr %pb, align 1
  %pair = call { <4 x i32>, <4 x i1> } @llvm.umul.with.overflow.v4i32(<4 x i32> %a, <4 x i32> %b)
  %r = extractvalue { <4 x i32>, <4 x i1> } %pair, 0
  store <4 x i32> %r, ptr %out, align 1
  %o = extractvalue { <4 x i32>, <4 x i1> } %pair, 1
  %bytes = zext <4 x i1> %o to <4 x i8>
  store <4 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <4 x i32>, <4 x i1> } @llvm.smul.with.overflow.v4i32(<4 x i32>, <4 x i32>)
define void @smul_v4i32(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <4 x i32>, ptr %pa, align 1
  %b = load <4 x i32>, ptr %pb, align 1
  %pair = call { <4 x i32>, <4 x i1> } @llvm.smul.with.overflow.v4i32(<4 x i32> %a, <4 x i32> %b)
  %r = extractvalue { <4 x i32>, <4 x i1> } %pair, 0
  store <4 x i32> %r, ptr %out, align 1
  %o = extractvalue { <4 x i32>, <4 x i1> } %pair, 1
  %bytes = zext <4 x i1> %o to <4 x i8>
  store <4 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <8 x i16>, <8 x i1> } @llvm.umul.with.overflow.v8i16(<8 x i16>, <8 x i16>)
define void @umul_v8i16(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <8 x i16>, ptr %pa, align 1
  %b = load <8 x i16>, ptr %pb, align 1
  %pair = call { <8 x i16>, <8 x i1> } @llvm.umul.with.overflow.v8i16(<8 x i16> %a, <8 x i16> %b)
  %r = extractvalue { <8 x i16>, <8 x i1> } %pair, 0
  store <8 x i16> %r, ptr %out, align 1
  %o = extractvalue { <8 x i16>, <8 x i1> } %pair, 1
  %bytes = zext <8 x i1> %o to <8 x i8>
  store <8 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <8 x i16>, <8 x i1> } @llvm.smul.with.overflow.v8i16(<8 x i16>, <8 x i16>)
define void @smul_v8i16(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <8 x i16>, ptr %pa, align 1
  %b = load <8 x i16>, ptr %pb, align 1
  %pair = call { <8 x i16>, <8 x i1> } @llvm.smul.with.overflow.v8i16(<8 x i16> %a, <8 x i16> %b)
  %r = extractvalue { <8 x i16>, <8 x i1> } %pair, 0
  store <8 x i16> %r, ptr %out, align 1
  %o = extractvalue { <8 x i16>, <8 x i1> } %pair, 1
  %bytes = zext <8 x i1> %o to <8 x i8>
  store <8 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <16 x i8>, <16 x i1> } @llvm.umul.with.overflow.v16i8(<16 x i8>, <16 x i8>)
define void @umul_v16i8(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %pair = call { <16 x i8>, <16 x i1> } @llvm.umul.with.overflow.v16i8(<16 x i8> %a, <16 x i8> %b)
  %r = extractvalue { <16 x i8>, <16 x i1> } %pair, 0
  store <16 x i8> %r, ptr %out, align 1
  %o = extractvalue { <16 x i8>, <16 x i1> } %pair, 1
  %bytes = zext <16 x i1> %o to <16 x i8>
  store <16 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <16 x i8>, <16 x i1> } @llvm.smul.with.overflow.v16i8(<16 x i8>, <16 x i8>)
define void @smul_v16i8(ptr %out, ptr %flags, ptr %pa, ptr %pb) {
  %a = load <16 x i8>, ptr %pa, align 1
  %b = load <16 x i8>, ptr %pb, align 1
  %pair = call { <16 x i8>, <16 x i1> } @llvm.smul.with.overflow.v16i8(<16 x i8> %a, <16 x i8> %b)
  %r = extractvalue { <16 x i8>, <16 x i1> } %pair, 0
  store <16 x i8> %r, ptr %out, align 1
  %o = extractvalue { <16 x i8>, <16 x i1> } %pair, 1
  %bytes = zext <16 x i1> %o to <16 x i8>
  store <16 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <16 x i16>, <16 x i1> } @llvm.umul.with.overflow.v16i16(<16 x i16>, <16 x i16>)
define void @umul_v16i16(ptr %out, ptr %flags, ptr %pa, ptr %pb) "target-features"="+avx2" {
  %a = load <16 x i16>, ptr %pa, align 1
  %b = load <16 x i16>, ptr %pb, align 1
  %pair = call { <16 x i16>, <16 x i1> } @llvm.umul.with.overflow.v16i16(<16 x i16> %a, <16 x i16> %b)
  %r = extractvalue { <16 x i16>, <16 x i1> } %pair, 0
  store <16 x i16> %r, ptr %out, align 1
  %o = extractvalue { <16 x i16>, <16 x i1> } %pair, 1
  %bytes = zext <16 x i1> %o to <16 x i8>
  store <16 x i8> %bytes, ptr %flags, align 1
  ret void
}

declare { <16 x i16>, <16 x i1> } @llvm.smul.with.overflow.v16i16(<16 x i16>, <16 x i16>)
define void @smul_v16i16(ptr %out, ptr %flags, ptr %pa, ptr %pb) "target-features"="+avx2" {
  %a = load <16 x i16>, ptr %pa, align 1
  %b = load <16 x i16>, ptr %pb, align 1
  %pair = call { <16 x i16>, <16 x i1> } @llvm.smul.with.overflow.v16i16(<16 x i16> %a, <16 x i16> %b)
  %r = extractvalue { <16 x i16>, <16 x i1> } %pair, 0
  store <16 x i16> %r, ptr %out, align 1
  %o = extractvalue { <16 x i16>, <16 x i1> } %pair, 1
  %bytes = zext <16 x i1> %o to <16 x i8>
  store <16 x i8> %bytes, ptr %flags, align 1
  ret void
}

; Only the first lane's flag is read: one seto, of that lane's mul.
define i32 @umul_v8i64_lane0(ptr %out, ptr %pa, ptr %pb) {
  %a = load <8 x i64>, ptr %pa, align 1
  %b = load <8 x i64>, ptr %pb, align 1
  %pair = call { <8 x i64>, <8 x i1> } @llvm.umul.with.overflow.v8i64(<8 x i64> %a, <8 x i64> %b)
  %r = extractvalue { <8 x i64>, <8 x i1> } %pair, 0
  store <8 x i64> %r, ptr %out, align 1
  %o = extractvalue { <8 x i64>, <8 x i1> } %pair, 1
  %bit = extractelement <8 x i1> %o, i32 0
  %flag = zext i1 %bit to i32
  ret i32 %flag
}
