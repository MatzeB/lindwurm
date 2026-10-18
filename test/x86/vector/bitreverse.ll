target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare i8 @llvm.bitreverse.i8(i8)
define i8 @reverse8(i8 %x) #0 {
 %r = call i8 @llvm.bitreverse.i8(i8 %x)
 ret i8 %r
}
declare <16 x i8> @llvm.bitreverse.v16i8(<16 x i8>)
define void @reverse_v16i8(ptr %in, ptr %out) #0 {
 %x = load <16 x i8>, ptr %in, align 1
 %r = call <16 x i8> @llvm.bitreverse.v16i8(<16 x i8> %x)
 store <16 x i8> %r, ptr %out, align 1
 ret void
}
declare <32 x i8> @llvm.bitreverse.v32i8(<32 x i8>)
define void @reverse_v32i8(ptr %in, ptr %out) #0 {
 %x = load <32 x i8>, ptr %in, align 1
 %r = call <32 x i8> @llvm.bitreverse.v32i8(<32 x i8> %x)
 store <32 x i8> %r, ptr %out, align 1
 ret void
}
declare i16 @llvm.bitreverse.i16(i16)
define i16 @reverse16(i16 %x) #0 {
 %r = call i16 @llvm.bitreverse.i16(i16 %x)
 ret i16 %r
}
declare <8 x i16> @llvm.bitreverse.v8i16(<8 x i16>)
define void @reverse_v8i16(ptr %in, ptr %out) #0 {
 %x = load <8 x i16>, ptr %in, align 1
 %r = call <8 x i16> @llvm.bitreverse.v8i16(<8 x i16> %x)
 store <8 x i16> %r, ptr %out, align 1
 ret void
}
declare <16 x i16> @llvm.bitreverse.v16i16(<16 x i16>)
define void @reverse_v16i16(ptr %in, ptr %out) #0 {
 %x = load <16 x i16>, ptr %in, align 1
 %r = call <16 x i16> @llvm.bitreverse.v16i16(<16 x i16> %x)
 store <16 x i16> %r, ptr %out, align 1
 ret void
}
declare i32 @llvm.bitreverse.i32(i32)
define i32 @reverse32(i32 %x) #0 {
 %r = call i32 @llvm.bitreverse.i32(i32 %x)
 ret i32 %r
}
declare <4 x i32> @llvm.bitreverse.v4i32(<4 x i32>)
define void @reverse_v4i32(ptr %in, ptr %out) #0 {
 %x = load <4 x i32>, ptr %in, align 1
 %r = call <4 x i32> @llvm.bitreverse.v4i32(<4 x i32> %x)
 store <4 x i32> %r, ptr %out, align 1
 ret void
}
declare <8 x i32> @llvm.bitreverse.v8i32(<8 x i32>)
define void @reverse_v8i32(ptr %in, ptr %out) #0 {
 %x = load <8 x i32>, ptr %in, align 1
 %r = call <8 x i32> @llvm.bitreverse.v8i32(<8 x i32> %x)
 store <8 x i32> %r, ptr %out, align 1
 ret void
}
declare i64 @llvm.bitreverse.i64(i64)
define i64 @reverse64(i64 %x) #0 {
 %r = call i64 @llvm.bitreverse.i64(i64 %x)
 ret i64 %r
}
declare <2 x i64> @llvm.bitreverse.v2i64(<2 x i64>)
define void @reverse_v2i64(ptr %in, ptr %out) #0 {
 %x = load <2 x i64>, ptr %in, align 1
 %r = call <2 x i64> @llvm.bitreverse.v2i64(<2 x i64> %x)
 store <2 x i64> %r, ptr %out, align 1
 ret void
}
declare <4 x i64> @llvm.bitreverse.v4i64(<4 x i64>)
define void @reverse_v4i64(ptr %in, ptr %out) #0 {
 %x = load <4 x i64>, ptr %in, align 1
 %r = call <4 x i64> @llvm.bitreverse.v4i64(<4 x i64> %x)
 store <4 x i64> %r, ptr %out, align 1
 ret void
}
attributes #0 = { "target-features"="+ssse3,+avx2,+gfni" }
