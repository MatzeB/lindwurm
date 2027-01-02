target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Population counts of integers and vectors, read from memory so that the
; checker can pass any bits, against their llc copies. Odd widths truncate
; a loaded word: memory an equal store did not write has no such value.

define i4 @count_i4(ptr %p) {
  %word = load i32, ptr %p
  %x = trunc i32 %word to i4
  %c = call i4 @llvm.ctpop.i4(i4 %x)
  ret i4 %c
}

define i8 @count_i8(ptr %p) {
  %x = load i8, ptr %p
  %c = call i8 @llvm.ctpop.i8(i8 %x)
  ret i8 %c
}

define i13 @count_i13(ptr %p) {
  %word = load i32, ptr %p
  %x = trunc i32 %word to i13
  %c = call i13 @llvm.ctpop.i13(i13 %x)
  ret i13 %c
}

define i16 @count_i16(ptr %p) {
  %x = load i16, ptr %p
  %c = call i16 @llvm.ctpop.i16(i16 %x)
  ret i16 %c
}

define i20 @count_i20(ptr %p) {
  %word = load i32, ptr %p
  %x = trunc i32 %word to i20
  %c = call i20 @llvm.ctpop.i20(i20 %x)
  ret i20 %c
}

define i32 @count_i32(ptr %p) {
  %x = load i32, ptr %p
  %c = call i32 @llvm.ctpop.i32(i32 %x)
  ret i32 %c
}

define i33 @count_i33(ptr %p) {
  %word = load i64, ptr %p
  %x = trunc i64 %word to i33
  %c = call i33 @llvm.ctpop.i33(i33 %x)
  ret i33 %c
}

define i64 @count_i64(ptr %p) {
  %x = load i64, ptr %p
  %c = call i64 @llvm.ctpop.i64(i64 %x)
  ret i64 %c
}

define i128 @count_i128(ptr %p) {
  %x = load i128, ptr %p
  %c = call i128 @llvm.ctpop.i128(i128 %x)
  ret i128 %c
}

define void @count_v8i8(ptr %p, ptr %r) {
  %x = load <8 x i8>, ptr %p
  %c = call <8 x i8> @llvm.ctpop.v8i8(<8 x i8> %x)
  store <8 x i8> %c, ptr %r
  ret void
}

define void @count_v16i8(ptr %p, ptr %r) {
  %x = load <16 x i8>, ptr %p
  %c = call <16 x i8> @llvm.ctpop.v16i8(<16 x i8> %x)
  store <16 x i8> %c, ptr %r
  ret void
}

define void @count_v4i16(ptr %p, ptr %r) {
  %x = load <4 x i16>, ptr %p
  %c = call <4 x i16> @llvm.ctpop.v4i16(<4 x i16> %x)
  store <4 x i16> %c, ptr %r
  ret void
}

define void @count_v8i16(ptr %p, ptr %r) {
  %x = load <8 x i16>, ptr %p
  %c = call <8 x i16> @llvm.ctpop.v8i16(<8 x i16> %x)
  store <8 x i16> %c, ptr %r
  ret void
}

define void @count_v2i32(ptr %p, ptr %r) {
  %x = load <2 x i32>, ptr %p
  %c = call <2 x i32> @llvm.ctpop.v2i32(<2 x i32> %x)
  store <2 x i32> %c, ptr %r
  ret void
}

define void @count_v4i32(ptr %p, ptr %r) {
  %x = load <4 x i32>, ptr %p
  %c = call <4 x i32> @llvm.ctpop.v4i32(<4 x i32> %x)
  store <4 x i32> %c, ptr %r
  ret void
}

define void @count_v2i64(ptr %p, ptr %r) {
  %x = load <2 x i64>, ptr %p
  %c = call <2 x i64> @llvm.ctpop.v2i64(<2 x i64> %x)
  store <2 x i64> %c, ptr %r
  ret void
}

define void @count_v8i32(ptr %p, ptr %r) {
  %x = load <8 x i32>, ptr %p
  %c = call <8 x i32> @llvm.ctpop.v8i32(<8 x i32> %x)
  store <8 x i32> %c, ptr %r
  ret void
}
declare i4 @llvm.ctpop.i4(i4)
declare i8 @llvm.ctpop.i8(i8)
declare i13 @llvm.ctpop.i13(i13)
declare i16 @llvm.ctpop.i16(i16)
declare i20 @llvm.ctpop.i20(i20)
declare i32 @llvm.ctpop.i32(i32)
declare i33 @llvm.ctpop.i33(i33)
declare i64 @llvm.ctpop.i64(i64)
declare i128 @llvm.ctpop.i128(i128)
declare <8 x i8> @llvm.ctpop.v8i8(<8 x i8>)
declare <16 x i8> @llvm.ctpop.v16i8(<16 x i8>)
declare <4 x i16> @llvm.ctpop.v4i16(<4 x i16>)
declare <8 x i16> @llvm.ctpop.v8i16(<8 x i16>)
declare <2 x i32> @llvm.ctpop.v2i32(<2 x i32>)
declare <4 x i32> @llvm.ctpop.v4i32(<4 x i32>)
declare <2 x i64> @llvm.ctpop.v2i64(<2 x i64>)
declare <8 x i32> @llvm.ctpop.v8i32(<8 x i32>)
