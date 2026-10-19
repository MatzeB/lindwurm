; Packed integer min/max forms, ISA fallbacks, and shuffle reductions.
declare <8 x i16> @llvm.smin.v8i16(<8 x i16>, <8 x i16>)
define void @smin_8i16(ptr %p, ptr %q, ptr %out) "target-features"="" {
  %a = load <8 x i16>, ptr %p, align 1
  %b = load <8 x i16>, ptr %q, align 1
  %v = call <8 x i16> @llvm.smin.v8i16(<8 x i16> %a, <8 x i16> %b)
  store <8 x i16> %v, ptr %out, align 1
  ret void
}
declare <8 x i16> @llvm.smax.v8i16(<8 x i16>, <8 x i16>)
define void @smax_8i16(ptr %p, ptr %q, ptr %out) "target-features"="" {
  %a = load <8 x i16>, ptr %p, align 1
  %b = load <8 x i16>, ptr %q, align 1
  %v = call <8 x i16> @llvm.smax.v8i16(<8 x i16> %a, <8 x i16> %b)
  store <8 x i16> %v, ptr %out, align 1
  ret void
}
declare <16 x i8> @llvm.umin.v16i8(<16 x i8>, <16 x i8>)
define void @umin_16i8(ptr %p, ptr %q, ptr %out) "target-features"="" {
  %a = load <16 x i8>, ptr %p, align 1
  %b = load <16 x i8>, ptr %q, align 1
  %v = call <16 x i8> @llvm.umin.v16i8(<16 x i8> %a, <16 x i8> %b)
  store <16 x i8> %v, ptr %out, align 1
  ret void
}
declare <16 x i8> @llvm.umax.v16i8(<16 x i8>, <16 x i8>)
define void @umax_16i8(ptr %p, ptr %q, ptr %out) "target-features"="" {
  %a = load <16 x i8>, ptr %p, align 1
  %b = load <16 x i8>, ptr %q, align 1
  %v = call <16 x i8> @llvm.umax.v16i8(<16 x i8> %a, <16 x i8> %b)
  store <16 x i8> %v, ptr %out, align 1
  ret void
}
declare <16 x i8> @llvm.smin.v16i8(<16 x i8>, <16 x i8>)
define void @smin_16i8(ptr %p, ptr %q, ptr %out) "target-features"="+sse4.1" {
  %a = load <16 x i8>, ptr %p, align 1
  %b = load <16 x i8>, ptr %q, align 1
  %v = call <16 x i8> @llvm.smin.v16i8(<16 x i8> %a, <16 x i8> %b)
  store <16 x i8> %v, ptr %out, align 1
  ret void
}
declare <4 x i32> @llvm.smax.v4i32(<4 x i32>, <4 x i32>)
define void @smax_4i32(ptr %p, ptr %q, ptr %out) "target-features"="+sse4.1" {
  %a = load <4 x i32>, ptr %p, align 1
  %b = load <4 x i32>, ptr %q, align 1
  %v = call <4 x i32> @llvm.smax.v4i32(<4 x i32> %a, <4 x i32> %b)
  store <4 x i32> %v, ptr %out, align 1
  ret void
}
declare <8 x i16> @llvm.umin.v8i16(<8 x i16>, <8 x i16>)
define void @umin_8i16(ptr %p, ptr %q, ptr %out) "target-features"="+sse4.1" {
  %a = load <8 x i16>, ptr %p, align 1
  %b = load <8 x i16>, ptr %q, align 1
  %v = call <8 x i16> @llvm.umin.v8i16(<8 x i16> %a, <8 x i16> %b)
  store <8 x i16> %v, ptr %out, align 1
  ret void
}
declare <4 x i32> @llvm.umax.v4i32(<4 x i32>, <4 x i32>)
define void @umax_4i32(ptr %p, ptr %q, ptr %out) "target-features"="+sse4.1" {
  %a = load <4 x i32>, ptr %p, align 1
  %b = load <4 x i32>, ptr %q, align 1
  %v = call <4 x i32> @llvm.umax.v4i32(<4 x i32> %a, <4 x i32> %b)
  store <4 x i32> %v, ptr %out, align 1
  ret void
}
declare <8 x i32> @llvm.smin.v8i32(<8 x i32>, <8 x i32>)
define void @smin_8i32(ptr %p, ptr %q, ptr %out) "target-features"="+avx2" {
  %a = load <8 x i32>, ptr %p, align 1
  %b = load <8 x i32>, ptr %q, align 1
  %v = call <8 x i32> @llvm.smin.v8i32(<8 x i32> %a, <8 x i32> %b)
  store <8 x i32> %v, ptr %out, align 1
  ret void
}
declare <16 x i16> @llvm.umax.v16i16(<16 x i16>, <16 x i16>)
define void @umax_16i16(ptr %p, ptr %q, ptr %out) "target-features"="+avx2" {
  %a = load <16 x i16>, ptr %p, align 1
  %b = load <16 x i16>, ptr %q, align 1
  %v = call <16 x i16> @llvm.umax.v16i16(<16 x i16> %a, <16 x i16> %b)
  store <16 x i16> %v, ptr %out, align 1
  ret void
}
declare <4 x i32> @llvm.smin.v4i32(<4 x i32>, <4 x i32>)
define void @smin_4i32(ptr %p, ptr %q, ptr %out) "target-features"="" {
  %a = load <4 x i32>, ptr %p, align 1
  %b = load <4 x i32>, ptr %q, align 1
  %v = call <4 x i32> @llvm.smin.v4i32(<4 x i32> %a, <4 x i32> %b)
  store <4 x i32> %v, ptr %out, align 1
  ret void
}
declare <2 x i64> @llvm.umax.v2i64(<2 x i64>, <2 x i64>)
define void @umax_2i64(ptr %p, ptr %q, ptr %out) "target-features"="+sse4.2" {
  %a = load <2 x i64>, ptr %p, align 1
  %b = load <2 x i64>, ptr %q, align 1
  %v = call <2 x i64> @llvm.umax.v2i64(<2 x i64> %a, <2 x i64> %b)
  store <2 x i64> %v, ptr %out, align 1
  ret void
}
declare i16 @llvm.vector.reduce.smin.v8i16(<8 x i16>)
define i16 @reduce_smin_8i16(ptr %p) "target-features"="" {
  %a = load <8 x i16>, ptr %p, align 1
  %v = call i16 @llvm.vector.reduce.smin.v8i16(<8 x i16> %a)
  ret i16 %v
}
declare i32 @llvm.vector.reduce.smax.v8i32(<8 x i32>)
define i32 @reduce_smax_8i32(ptr %p) "target-features"="+avx2" {
  %a = load <8 x i32>, ptr %p, align 1
  %v = call i32 @llvm.vector.reduce.smax.v8i32(<8 x i32> %a)
  ret i32 %v
}
declare i8 @llvm.vector.reduce.umin.v16i8(<16 x i8>)
define i8 @reduce_umin_16i8(ptr %p) "target-features"="" {
  %a = load <16 x i8>, ptr %p, align 1
  %v = call i8 @llvm.vector.reduce.umin.v16i8(<16 x i8> %a)
  ret i8 %v
}
declare i16 @llvm.vector.reduce.umax.v8i16(<8 x i16>)
define i16 @reduce_umax_8i16(ptr %p) "target-features"="+sse4.1" {
  %a = load <8 x i16>, ptr %p, align 1
  %v = call i16 @llvm.vector.reduce.umax.v8i16(<8 x i16> %a)
  ret i16 %v
}
; Without their own instruction: a compare and a select.
declare <4 x i32> @llvm.umin.v4i32(<4 x i32>, <4 x i32>)
define void @umin_4i32(ptr %p, ptr %q, ptr %out) "target-features"="" {
  %a = load <4 x i32>, ptr %p, align 1
  %b = load <4 x i32>, ptr %q, align 1
  %v = call <4 x i32> @llvm.umin.v4i32(<4 x i32> %a, <4 x i32> %b)
  store <4 x i32> %v, ptr %out, align 1
  ret void
}
declare <16 x i8> @llvm.smax.v16i8(<16 x i8>, <16 x i8>)
define void @smax_16i8(ptr %p, ptr %q, ptr %out) "target-features"="" {
  %a = load <16 x i8>, ptr %p, align 1
  %b = load <16 x i8>, ptr %q, align 1
  %v = call <16 x i8> @llvm.smax.v16i8(<16 x i8> %a, <16 x i8> %b)
  store <16 x i8> %v, ptr %out, align 1
  ret void
}
declare <8 x i16> @llvm.umax.v8i16(<8 x i16>, <8 x i16>)
define void @umax_8i16(ptr %p, ptr %q, ptr %out) "target-features"="" {
  %a = load <8 x i16>, ptr %p, align 1
  %b = load <8 x i16>, ptr %q, align 1
  %v = call <8 x i16> @llvm.umax.v8i16(<8 x i16> %a, <8 x i16> %b)
  store <8 x i16> %v, ptr %out, align 1
  ret void
}
declare <2 x i64> @llvm.umin.v2i64(<2 x i64>, <2 x i64>)
define void @umin_2i64(ptr %p, ptr %q, ptr %out) "target-features"="+sse4.2" {
  %a = load <2 x i64>, ptr %p, align 1
  %b = load <2 x i64>, ptr %q, align 1
  %v = call <2 x i64> @llvm.umin.v2i64(<2 x i64> %a, <2 x i64> %b)
  store <2 x i64> %v, ptr %out, align 1
  ret void
}
declare <4 x i64> @llvm.smin.v4i64(<4 x i64>, <4 x i64>)
define void @smin_4i64(ptr %p, ptr %q, ptr %out) "target-features"="+avx2" {
  %a = load <4 x i64>, ptr %p, align 1
  %b = load <4 x i64>, ptr %q, align 1
  %v = call <4 x i64> @llvm.smin.v4i64(<4 x i64> %a, <4 x i64> %b)
  store <4 x i64> %v, ptr %out, align 1
  ret void
}
declare <4 x i64> @llvm.umax.v4i64(<4 x i64>, <4 x i64>)
define void @umax_4i64(ptr %p, ptr %q, ptr %out) "target-features"="+avx2" {
  %a = load <4 x i64>, ptr %p, align 1
  %b = load <4 x i64>, ptr %q, align 1
  %v = call <4 x i64> @llvm.umax.v4i64(<4 x i64> %a, <4 x i64> %b)
  store <4 x i64> %v, ptr %out, align 1
  ret void
}
declare <8 x i64> @llvm.smax.v8i64(<8 x i64>, <8 x i64>)
define void @smax_8i64(ptr %p, ptr %q, ptr %out) "target-features"="+avx2" {
  %a = load <8 x i64>, ptr %p, align 1
  %b = load <8 x i64>, ptr %q, align 1
  %v = call <8 x i64> @llvm.smax.v8i64(<8 x i64> %a, <8 x i64> %b)
  store <8 x i64> %v, ptr %out, align 1
  ret void
}
declare i32 @llvm.vector.reduce.smax.v4i32(<4 x i32>)
define i32 @reduce_smax_4i32(ptr %p) "target-features"="" {
  %a = load <4 x i32>, ptr %p, align 1
  %v = call i32 @llvm.vector.reduce.smax.v4i32(<4 x i32> %a)
  ret i32 %v
}
declare i64 @llvm.vector.reduce.smin.v4i64(<4 x i64>)
define i64 @reduce_smin_4i64(ptr %p) "target-features"="+avx2" {
  %a = load <4 x i64>, ptr %p, align 1
  %v = call i64 @llvm.vector.reduce.smin.v4i64(<4 x i64> %a)
  ret i64 %v
}
declare i64 @llvm.vector.reduce.umax.v4i64(<4 x i64>)
define i64 @reduce_umax_4i64(ptr %p) "target-features"="+avx2" {
  %a = load <4 x i64>, ptr %p, align 1
  %v = call i64 @llvm.vector.reduce.umax.v4i64(<4 x i64> %a)
  ret i64 %v
}
declare i64 @llvm.vector.reduce.umin.v8i64(<8 x i64>)
define i64 @reduce_umin_8i64(ptr %p) "target-features"="+sse4.2" {
  %a = load <8 x i64>, ptr %p, align 1
  %v = call i64 @llvm.vector.reduce.umin.v8i64(<8 x i64> %a)
  ret i64 %v
}
