; Independently written byte-column reconstruction tests. No hash/game code.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

declare <5 x i8> @llvm.masked.load.v5i8.p0(ptr, <5 x i1>, <5 x i8>)
declare i64 @llvm.vector.reduce.or.v8i64(<8 x i64>)

define <2 x i32> @read_pairs(ptr %p, ptr %out) {
entry:
  %bytes = load <8 x i8>, ptr %p, align 1
  %c0 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 0, i32 4>
  %c1 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 1, i32 5>
  %c2 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 2, i32 6>
  %c3 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 3, i32 7>
  %a = zext <2 x i8> %c0 to <2 x i16>
  %b = zext <2 x i8> %c1 to <2 x i16>
  %b8 = shl <2 x i16> %b, <i16 8, i16 8>
  %ab = or <2 x i16> %a, %b8
  %low = zext <2 x i16> %ab to <2 x i32>
  %c = zext <2 x i8> %c2 to <2 x i32>
  %c16 = shl <2 x i32> %c, <i32 16, i32 16>
  %abc = or <2 x i32> %low, %c16
  %d = zext <2 x i8> %c3 to <2 x i32>
  %d24 = shl <2 x i32> %d, <i32 24, i32 24>
  %result = or <2 x i32> %abc, %d24
  ret <2 x i32> %result
}

define <2 x i32> @read_columns(ptr %p, ptr %out) {
entry:
  %p0 = getelementptr i8, ptr %p, i64 0
  %v0 = call <5 x i8> @llvm.masked.load.v5i8.p0(ptr align 1 %p0, <5 x i1> <i1 true, i1 false, i1 false, i1 false, i1 true>, <5 x i8> poison)
  %c0 = shufflevector <5 x i8> %v0, <5 x i8> poison, <2 x i32> <i32 0, i32 4>
  %p1 = getelementptr i8, ptr %p, i64 1
  %v1 = call <5 x i8> @llvm.masked.load.v5i8.p0(ptr align 1 %p1, <5 x i1> <i1 true, i1 false, i1 false, i1 false, i1 true>, <5 x i8> poison)
  %c1 = shufflevector <5 x i8> %v1, <5 x i8> poison, <2 x i32> <i32 0, i32 4>
  %p2 = getelementptr i8, ptr %p, i64 2
  %v2 = call <5 x i8> @llvm.masked.load.v5i8.p0(ptr align 1 %p2, <5 x i1> <i1 true, i1 false, i1 false, i1 false, i1 true>, <5 x i8> poison)
  %c2 = shufflevector <5 x i8> %v2, <5 x i8> poison, <2 x i32> <i32 0, i32 4>
  %p3 = getelementptr i8, ptr %p, i64 3
  %v3 = call <5 x i8> @llvm.masked.load.v5i8.p0(ptr align 1 %p3, <5 x i1> <i1 true, i1 false, i1 false, i1 false, i1 true>, <5 x i8> poison)
  %c3 = shufflevector <5 x i8> %v3, <5 x i8> poison, <2 x i32> <i32 0, i32 4>
  %a = zext <2 x i8> %c0 to <2 x i16>
  %b = zext <2 x i8> %c1 to <2 x i16>
  %b8 = shl <2 x i16> %b, <i16 8, i16 8>
  %ab = or <2 x i16> %a, %b8
  %low = zext <2 x i16> %ab to <2 x i32>
  %c = zext <2 x i8> %c2 to <2 x i32>
  %c16 = shl <2 x i32> %c, <i32 16, i32 16>
  %abc = or <2 x i32> %low, %c16
  %d = zext <2 x i8> %c3 to <2 x i32>
  %d24 = shl <2 x i32> %d, <i32 24, i32 24>
  %result = or <2 x i32> %abc, %d24
  ret <2 x i32> %result
}

define <2 x i32> @read_hole(ptr %p, ptr %out) {
entry:
  %bytes = load <8 x i8>, ptr %p, align 1
  %c0 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 0, i32 4>
  %c1 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 1, i32 5>
  %c2 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 2, i32 6>
  %c3 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 3, i32 6>
  %a = zext <2 x i8> %c0 to <2 x i16>
  %b = zext <2 x i8> %c1 to <2 x i16>
  %b8 = shl <2 x i16> %b, <i16 8, i16 8>
  %ab = or <2 x i16> %a, %b8
  %low = zext <2 x i16> %ab to <2 x i32>
  %c = zext <2 x i8> %c2 to <2 x i32>
  %c16 = shl <2 x i32> %c, <i32 16, i32 16>
  %abc = or <2 x i32> %low, %c16
  %d = zext <2 x i8> %c3 to <2 x i32>
  %d24 = shl <2 x i32> %d, <i32 24, i32 24>
  %result = or <2 x i32> %abc, %d24
  ret <2 x i32> %result
}

define <2 x i32> @read_volatile(ptr %p, ptr %out) {
entry:
  %bytes = load volatile <8 x i8>, ptr %p, align 1
  %c0 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 0, i32 4>
  %c1 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 1, i32 5>
  %c2 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 2, i32 6>
  %c3 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 3, i32 7>
  %a = zext <2 x i8> %c0 to <2 x i16>
  %b = zext <2 x i8> %c1 to <2 x i16>
  %b8 = shl <2 x i16> %b, <i16 8, i16 8>
  %ab = or <2 x i16> %a, %b8
  %low = zext <2 x i16> %ab to <2 x i32>
  %c = zext <2 x i8> %c2 to <2 x i32>
  %c16 = shl <2 x i32> %c, <i32 16, i32 16>
  %abc = or <2 x i32> %low, %c16
  %d = zext <2 x i8> %c3 to <2 x i32>
  %d24 = shl <2 x i32> %d, <i32 24, i32 24>
  %result = or <2 x i32> %abc, %d24
  ret <2 x i32> %result
}

define <2 x i32> @read_after_alias_store(ptr %p, ptr %out) {
entry:
  %lo = load <4 x i8>, ptr %p, align 1
  %hi_ptr = getelementptr i8, ptr %p, i64 4
  %write_ptr = getelementptr i8, ptr %p, i64 0
  store i8 0, ptr %write_ptr, align 1
  %hi = load <4 x i8>, ptr %hi_ptr, align 1
  %bytes = shufflevector <4 x i8> %lo, <4 x i8> %hi, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %c0 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 0, i32 4>
  %c1 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 1, i32 5>
  %c2 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 2, i32 6>
  %c3 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 3, i32 7>
  %a = zext <2 x i8> %c0 to <2 x i16>
  %b = zext <2 x i8> %c1 to <2 x i16>
  %b8 = shl <2 x i16> %b, <i16 8, i16 8>
  %ab = or <2 x i16> %a, %b8
  %low = zext <2 x i16> %ab to <2 x i32>
  %c = zext <2 x i8> %c2 to <2 x i32>
  %c16 = shl <2 x i32> %c, <i32 16, i32 16>
  %abc = or <2 x i32> %low, %c16
  %d = zext <2 x i8> %c3 to <2 x i32>
  %d24 = shl <2 x i32> %d, <i32 24, i32 24>
  %result = or <2 x i32> %abc, %d24
  ret <2 x i32> %result
}

define <2 x i32> @read_after_disjoint_store(ptr %p, ptr %out) {
entry:
  %lo = load <4 x i8>, ptr %p, align 1
  %hi_ptr = getelementptr i8, ptr %p, i64 4
  %write_ptr = getelementptr i8, ptr %p, i64 9
  store i8 0, ptr %write_ptr, align 1
  %hi = load <4 x i8>, ptr %hi_ptr, align 1
  %bytes = shufflevector <4 x i8> %lo, <4 x i8> %hi, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %c0 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 0, i32 4>
  %c1 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 1, i32 5>
  %c2 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 2, i32 6>
  %c3 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 3, i32 7>
  %a = zext <2 x i8> %c0 to <2 x i16>
  %b = zext <2 x i8> %c1 to <2 x i16>
  %b8 = shl <2 x i16> %b, <i16 8, i16 8>
  %ab = or <2 x i16> %a, %b8
  %low = zext <2 x i16> %ab to <2 x i32>
  %c = zext <2 x i8> %c2 to <2 x i32>
  %c16 = shl <2 x i32> %c, <i32 16, i32 16>
  %abc = or <2 x i32> %low, %c16
  %d = zext <2 x i8> %c3 to <2 x i32>
  %d24 = shl <2 x i32> %d, <i32 24, i32 24>
  %result = or <2 x i32> %abc, %d24
  ret <2 x i32> %result
}

define <2 x i32> @read_shared(ptr %p, ptr %out) {
entry:
  %bytes = load <8 x i8>, ptr %p, align 1
  store <8 x i8> %bytes, ptr %out, align 1
  %c0 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 0, i32 4>
  %c1 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 1, i32 5>
  %c2 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 2, i32 6>
  %c3 = shufflevector <8 x i8> %bytes, <8 x i8> poison, <2 x i32> <i32 3, i32 7>
  %a = zext <2 x i8> %c0 to <2 x i16>
  %b = zext <2 x i8> %c1 to <2 x i16>
  %b8 = shl <2 x i16> %b, <i16 8, i16 8>
  %ab = or <2 x i16> %a, %b8
  %low = zext <2 x i16> %ab to <2 x i32>
  %c = zext <2 x i8> %c2 to <2 x i32>
  %c16 = shl <2 x i32> %c, <i32 16, i32 16>
  %abc = or <2 x i32> %low, %c16
  %d = zext <2 x i8> %c3 to <2 x i32>
  %d24 = shl <2 x i32> %d, <i32 24, i32 24>
  %result = or <2 x i32> %abc, %d24
  ret <2 x i32> %result
}

define i64 @read_reduction(ptr %p) {
entry:
  %bytes = load <8 x i8>, ptr %p, align 1
  %wide = zext <8 x i8> %bytes to <8 x i64>
  %shifted = shl <8 x i64> %wide, <i64 0, i64 8, i64 16, i64 24, i64 32, i64 40, i64 48, i64 56>
  %result = call i64 @llvm.vector.reduce.or.v8i64(<8 x i64> %shifted)
  ret i64 %result
}
