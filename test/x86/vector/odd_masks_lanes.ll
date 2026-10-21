; Compares of vectors of an odd lane count, or one that is no power of
; two, and a select under their masks: the mask goes in the chunks of
; the select's widened pieces (`_chunked()` in isel/vector_legalize.py),
; not in pieces of its own lanes; and min/max of such vectors, which
; expand into those where x86 has no instruction for them.
; odd_masks_check.ll runs them.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare <12 x i8> @llvm.smin.v12i8(<12 x i8>, <12 x i8>)
declare <12 x i8> @llvm.umax.v12i8(<12 x i8>, <12 x i8>)
declare <3 x i16> @llvm.smin.v3i16(<3 x i16>, <3 x i16>)
declare <3 x i16> @llvm.umax.v3i16(<3 x i16>, <3 x i16>)
declare <3 x i32> @llvm.smin.v3i32(<3 x i32>, <3 x i32>)
declare <3 x i32> @llvm.umax.v3i32(<3 x i32>, <3 x i32>)
declare <5 x i16> @llvm.smin.v5i16(<5 x i16>, <5 x i16>)
declare <5 x i16> @llvm.umax.v5i16(<5 x i16>, <5 x i16>)
declare <5 x i8> @llvm.smin.v5i8(<5 x i8>, <5 x i8>)
declare <5 x i8> @llvm.umax.v5i8(<5 x i8>, <5 x i8>)
declare <6 x i16> @llvm.smin.v6i16(<6 x i16>, <6 x i16>)
declare <6 x i16> @llvm.umax.v6i16(<6 x i16>, <6 x i16>)
declare <6 x i8> @llvm.smin.v6i8(<6 x i8>, <6 x i8>)
declare <6 x i8> @llvm.umax.v6i8(<6 x i8>, <6 x i8>)
declare <7 x i16> @llvm.smin.v7i16(<7 x i16>, <7 x i16>)
declare <7 x i16> @llvm.umax.v7i16(<7 x i16>, <7 x i16>)
declare <7 x i8> @llvm.smin.v7i8(<7 x i8>, <7 x i8>)
declare <7 x i8> @llvm.umax.v7i8(<7 x i8>, <7 x i8>)

define void @slt_3xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <3 x i16>, ptr %p, align 1
  %b = load <3 x i16>, ptr %q, align 1
  %c = icmp slt <3 x i16> %a, %b
  %s = select <3 x i1> %c, <3 x i16> %a, <3 x i16> %b
  store <3 x i16> %s, ptr %o, align 1
  ret void
}

define void @ugt_3xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <3 x i16>, ptr %p, align 1
  %b = load <3 x i16>, ptr %q, align 1
  %c = icmp ugt <3 x i16> %a, %b
  %s = select <3 x i1> %c, <3 x i16> %a, <3 x i16> %b
  store <3 x i16> %s, ptr %o, align 1
  ret void
}

define void @smin_3xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <3 x i16>, ptr %p, align 1
  %b = load <3 x i16>, ptr %q, align 1
  %s = call <3 x i16> @llvm.smin.v3i16(<3 x i16> %a, <3 x i16> %b)
  store <3 x i16> %s, ptr %o, align 1
  ret void
}

define void @umax_3xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <3 x i16>, ptr %p, align 1
  %b = load <3 x i16>, ptr %q, align 1
  %s = call <3 x i16> @llvm.umax.v3i16(<3 x i16> %a, <3 x i16> %b)
  store <3 x i16> %s, ptr %o, align 1
  ret void
}

define void @slt_3xi32_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %c = icmp slt <3 x i32> %a, %b
  %s = select <3 x i1> %c, <3 x i32> %a, <3 x i32> %b
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

define void @ugt_3xi32_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %c = icmp ugt <3 x i32> %a, %b
  %s = select <3 x i1> %c, <3 x i32> %a, <3 x i32> %b
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

define void @smin_3xi32_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %s = call <3 x i32> @llvm.smin.v3i32(<3 x i32> %a, <3 x i32> %b)
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

define void @umax_3xi32_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %s = call <3 x i32> @llvm.umax.v3i32(<3 x i32> %a, <3 x i32> %b)
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

define void @slt_5xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <5 x i8>, ptr %p, align 1
  %b = load <5 x i8>, ptr %q, align 1
  %c = icmp slt <5 x i8> %a, %b
  %s = select <5 x i1> %c, <5 x i8> %a, <5 x i8> %b
  store <5 x i8> %s, ptr %o, align 1
  ret void
}

define void @ugt_5xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <5 x i8>, ptr %p, align 1
  %b = load <5 x i8>, ptr %q, align 1
  %c = icmp ugt <5 x i8> %a, %b
  %s = select <5 x i1> %c, <5 x i8> %a, <5 x i8> %b
  store <5 x i8> %s, ptr %o, align 1
  ret void
}

define void @smin_5xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <5 x i8>, ptr %p, align 1
  %b = load <5 x i8>, ptr %q, align 1
  %s = call <5 x i8> @llvm.smin.v5i8(<5 x i8> %a, <5 x i8> %b)
  store <5 x i8> %s, ptr %o, align 1
  ret void
}

define void @umax_5xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <5 x i8>, ptr %p, align 1
  %b = load <5 x i8>, ptr %q, align 1
  %s = call <5 x i8> @llvm.umax.v5i8(<5 x i8> %a, <5 x i8> %b)
  store <5 x i8> %s, ptr %o, align 1
  ret void
}

define void @slt_5xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <5 x i16>, ptr %p, align 1
  %b = load <5 x i16>, ptr %q, align 1
  %c = icmp slt <5 x i16> %a, %b
  %s = select <5 x i1> %c, <5 x i16> %a, <5 x i16> %b
  store <5 x i16> %s, ptr %o, align 1
  ret void
}

define void @ugt_5xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <5 x i16>, ptr %p, align 1
  %b = load <5 x i16>, ptr %q, align 1
  %c = icmp ugt <5 x i16> %a, %b
  %s = select <5 x i1> %c, <5 x i16> %a, <5 x i16> %b
  store <5 x i16> %s, ptr %o, align 1
  ret void
}

define void @smin_5xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <5 x i16>, ptr %p, align 1
  %b = load <5 x i16>, ptr %q, align 1
  %s = call <5 x i16> @llvm.smin.v5i16(<5 x i16> %a, <5 x i16> %b)
  store <5 x i16> %s, ptr %o, align 1
  ret void
}

define void @umax_5xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <5 x i16>, ptr %p, align 1
  %b = load <5 x i16>, ptr %q, align 1
  %s = call <5 x i16> @llvm.umax.v5i16(<5 x i16> %a, <5 x i16> %b)
  store <5 x i16> %s, ptr %o, align 1
  ret void
}

define void @slt_6xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <6 x i8>, ptr %p, align 1
  %b = load <6 x i8>, ptr %q, align 1
  %c = icmp slt <6 x i8> %a, %b
  %s = select <6 x i1> %c, <6 x i8> %a, <6 x i8> %b
  store <6 x i8> %s, ptr %o, align 1
  ret void
}

define void @ugt_6xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <6 x i8>, ptr %p, align 1
  %b = load <6 x i8>, ptr %q, align 1
  %c = icmp ugt <6 x i8> %a, %b
  %s = select <6 x i1> %c, <6 x i8> %a, <6 x i8> %b
  store <6 x i8> %s, ptr %o, align 1
  ret void
}

define void @smin_6xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <6 x i8>, ptr %p, align 1
  %b = load <6 x i8>, ptr %q, align 1
  %s = call <6 x i8> @llvm.smin.v6i8(<6 x i8> %a, <6 x i8> %b)
  store <6 x i8> %s, ptr %o, align 1
  ret void
}

define void @umax_6xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <6 x i8>, ptr %p, align 1
  %b = load <6 x i8>, ptr %q, align 1
  %s = call <6 x i8> @llvm.umax.v6i8(<6 x i8> %a, <6 x i8> %b)
  store <6 x i8> %s, ptr %o, align 1
  ret void
}

define void @slt_6xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <6 x i16>, ptr %p, align 1
  %b = load <6 x i16>, ptr %q, align 1
  %c = icmp slt <6 x i16> %a, %b
  %s = select <6 x i1> %c, <6 x i16> %a, <6 x i16> %b
  store <6 x i16> %s, ptr %o, align 1
  ret void
}

define void @ugt_6xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <6 x i16>, ptr %p, align 1
  %b = load <6 x i16>, ptr %q, align 1
  %c = icmp ugt <6 x i16> %a, %b
  %s = select <6 x i1> %c, <6 x i16> %a, <6 x i16> %b
  store <6 x i16> %s, ptr %o, align 1
  ret void
}

define void @smin_6xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <6 x i16>, ptr %p, align 1
  %b = load <6 x i16>, ptr %q, align 1
  %s = call <6 x i16> @llvm.smin.v6i16(<6 x i16> %a, <6 x i16> %b)
  store <6 x i16> %s, ptr %o, align 1
  ret void
}

define void @umax_6xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <6 x i16>, ptr %p, align 1
  %b = load <6 x i16>, ptr %q, align 1
  %s = call <6 x i16> @llvm.umax.v6i16(<6 x i16> %a, <6 x i16> %b)
  store <6 x i16> %s, ptr %o, align 1
  ret void
}

define void @slt_7xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <7 x i8>, ptr %p, align 1
  %b = load <7 x i8>, ptr %q, align 1
  %c = icmp slt <7 x i8> %a, %b
  %s = select <7 x i1> %c, <7 x i8> %a, <7 x i8> %b
  store <7 x i8> %s, ptr %o, align 1
  ret void
}

define void @ugt_7xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <7 x i8>, ptr %p, align 1
  %b = load <7 x i8>, ptr %q, align 1
  %c = icmp ugt <7 x i8> %a, %b
  %s = select <7 x i1> %c, <7 x i8> %a, <7 x i8> %b
  store <7 x i8> %s, ptr %o, align 1
  ret void
}

define void @smin_7xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <7 x i8>, ptr %p, align 1
  %b = load <7 x i8>, ptr %q, align 1
  %s = call <7 x i8> @llvm.smin.v7i8(<7 x i8> %a, <7 x i8> %b)
  store <7 x i8> %s, ptr %o, align 1
  ret void
}

define void @umax_7xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <7 x i8>, ptr %p, align 1
  %b = load <7 x i8>, ptr %q, align 1
  %s = call <7 x i8> @llvm.umax.v7i8(<7 x i8> %a, <7 x i8> %b)
  store <7 x i8> %s, ptr %o, align 1
  ret void
}

define void @slt_7xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <7 x i16>, ptr %p, align 1
  %b = load <7 x i16>, ptr %q, align 1
  %c = icmp slt <7 x i16> %a, %b
  %s = select <7 x i1> %c, <7 x i16> %a, <7 x i16> %b
  store <7 x i16> %s, ptr %o, align 1
  ret void
}

define void @ugt_7xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <7 x i16>, ptr %p, align 1
  %b = load <7 x i16>, ptr %q, align 1
  %c = icmp ugt <7 x i16> %a, %b
  %s = select <7 x i1> %c, <7 x i16> %a, <7 x i16> %b
  store <7 x i16> %s, ptr %o, align 1
  ret void
}

define void @smin_7xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <7 x i16>, ptr %p, align 1
  %b = load <7 x i16>, ptr %q, align 1
  %s = call <7 x i16> @llvm.smin.v7i16(<7 x i16> %a, <7 x i16> %b)
  store <7 x i16> %s, ptr %o, align 1
  ret void
}

define void @umax_7xi16_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <7 x i16>, ptr %p, align 1
  %b = load <7 x i16>, ptr %q, align 1
  %s = call <7 x i16> @llvm.umax.v7i16(<7 x i16> %a, <7 x i16> %b)
  store <7 x i16> %s, ptr %o, align 1
  ret void
}

define void @slt_12xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <12 x i8>, ptr %p, align 1
  %b = load <12 x i8>, ptr %q, align 1
  %c = icmp slt <12 x i8> %a, %b
  %s = select <12 x i1> %c, <12 x i8> %a, <12 x i8> %b
  store <12 x i8> %s, ptr %o, align 1
  ret void
}

define void @ugt_12xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <12 x i8>, ptr %p, align 1
  %b = load <12 x i8>, ptr %q, align 1
  %c = icmp ugt <12 x i8> %a, %b
  %s = select <12 x i1> %c, <12 x i8> %a, <12 x i8> %b
  store <12 x i8> %s, ptr %o, align 1
  ret void
}

define void @smin_12xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <12 x i8>, ptr %p, align 1
  %b = load <12 x i8>, ptr %q, align 1
  %s = call <12 x i8> @llvm.smin.v12i8(<12 x i8> %a, <12 x i8> %b)
  store <12 x i8> %s, ptr %o, align 1
  ret void
}

define void @umax_12xi8_sse2(ptr %p, ptr %q, ptr %o) #0 {
  %a = load <12 x i8>, ptr %p, align 1
  %b = load <12 x i8>, ptr %q, align 1
  %s = call <12 x i8> @llvm.umax.v12i8(<12 x i8> %a, <12 x i8> %b)
  store <12 x i8> %s, ptr %o, align 1
  ret void
}

define void @slt_3xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <3 x i16>, ptr %p, align 1
  %b = load <3 x i16>, ptr %q, align 1
  %c = icmp slt <3 x i16> %a, %b
  %s = select <3 x i1> %c, <3 x i16> %a, <3 x i16> %b
  store <3 x i16> %s, ptr %o, align 1
  ret void
}

define void @ugt_3xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <3 x i16>, ptr %p, align 1
  %b = load <3 x i16>, ptr %q, align 1
  %c = icmp ugt <3 x i16> %a, %b
  %s = select <3 x i1> %c, <3 x i16> %a, <3 x i16> %b
  store <3 x i16> %s, ptr %o, align 1
  ret void
}

define void @smin_3xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <3 x i16>, ptr %p, align 1
  %b = load <3 x i16>, ptr %q, align 1
  %s = call <3 x i16> @llvm.smin.v3i16(<3 x i16> %a, <3 x i16> %b)
  store <3 x i16> %s, ptr %o, align 1
  ret void
}

define void @umax_3xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <3 x i16>, ptr %p, align 1
  %b = load <3 x i16>, ptr %q, align 1
  %s = call <3 x i16> @llvm.umax.v3i16(<3 x i16> %a, <3 x i16> %b)
  store <3 x i16> %s, ptr %o, align 1
  ret void
}

define void @slt_3xi32_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %c = icmp slt <3 x i32> %a, %b
  %s = select <3 x i1> %c, <3 x i32> %a, <3 x i32> %b
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

define void @ugt_3xi32_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %c = icmp ugt <3 x i32> %a, %b
  %s = select <3 x i1> %c, <3 x i32> %a, <3 x i32> %b
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

define void @smin_3xi32_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %s = call <3 x i32> @llvm.smin.v3i32(<3 x i32> %a, <3 x i32> %b)
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

define void @umax_3xi32_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %s = call <3 x i32> @llvm.umax.v3i32(<3 x i32> %a, <3 x i32> %b)
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

define void @slt_5xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <5 x i8>, ptr %p, align 1
  %b = load <5 x i8>, ptr %q, align 1
  %c = icmp slt <5 x i8> %a, %b
  %s = select <5 x i1> %c, <5 x i8> %a, <5 x i8> %b
  store <5 x i8> %s, ptr %o, align 1
  ret void
}

define void @ugt_5xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <5 x i8>, ptr %p, align 1
  %b = load <5 x i8>, ptr %q, align 1
  %c = icmp ugt <5 x i8> %a, %b
  %s = select <5 x i1> %c, <5 x i8> %a, <5 x i8> %b
  store <5 x i8> %s, ptr %o, align 1
  ret void
}

define void @smin_5xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <5 x i8>, ptr %p, align 1
  %b = load <5 x i8>, ptr %q, align 1
  %s = call <5 x i8> @llvm.smin.v5i8(<5 x i8> %a, <5 x i8> %b)
  store <5 x i8> %s, ptr %o, align 1
  ret void
}

define void @umax_5xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <5 x i8>, ptr %p, align 1
  %b = load <5 x i8>, ptr %q, align 1
  %s = call <5 x i8> @llvm.umax.v5i8(<5 x i8> %a, <5 x i8> %b)
  store <5 x i8> %s, ptr %o, align 1
  ret void
}

define void @slt_5xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <5 x i16>, ptr %p, align 1
  %b = load <5 x i16>, ptr %q, align 1
  %c = icmp slt <5 x i16> %a, %b
  %s = select <5 x i1> %c, <5 x i16> %a, <5 x i16> %b
  store <5 x i16> %s, ptr %o, align 1
  ret void
}

define void @ugt_5xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <5 x i16>, ptr %p, align 1
  %b = load <5 x i16>, ptr %q, align 1
  %c = icmp ugt <5 x i16> %a, %b
  %s = select <5 x i1> %c, <5 x i16> %a, <5 x i16> %b
  store <5 x i16> %s, ptr %o, align 1
  ret void
}

define void @smin_5xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <5 x i16>, ptr %p, align 1
  %b = load <5 x i16>, ptr %q, align 1
  %s = call <5 x i16> @llvm.smin.v5i16(<5 x i16> %a, <5 x i16> %b)
  store <5 x i16> %s, ptr %o, align 1
  ret void
}

define void @umax_5xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <5 x i16>, ptr %p, align 1
  %b = load <5 x i16>, ptr %q, align 1
  %s = call <5 x i16> @llvm.umax.v5i16(<5 x i16> %a, <5 x i16> %b)
  store <5 x i16> %s, ptr %o, align 1
  ret void
}

define void @slt_6xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <6 x i8>, ptr %p, align 1
  %b = load <6 x i8>, ptr %q, align 1
  %c = icmp slt <6 x i8> %a, %b
  %s = select <6 x i1> %c, <6 x i8> %a, <6 x i8> %b
  store <6 x i8> %s, ptr %o, align 1
  ret void
}

define void @ugt_6xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <6 x i8>, ptr %p, align 1
  %b = load <6 x i8>, ptr %q, align 1
  %c = icmp ugt <6 x i8> %a, %b
  %s = select <6 x i1> %c, <6 x i8> %a, <6 x i8> %b
  store <6 x i8> %s, ptr %o, align 1
  ret void
}

define void @smin_6xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <6 x i8>, ptr %p, align 1
  %b = load <6 x i8>, ptr %q, align 1
  %s = call <6 x i8> @llvm.smin.v6i8(<6 x i8> %a, <6 x i8> %b)
  store <6 x i8> %s, ptr %o, align 1
  ret void
}

define void @umax_6xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <6 x i8>, ptr %p, align 1
  %b = load <6 x i8>, ptr %q, align 1
  %s = call <6 x i8> @llvm.umax.v6i8(<6 x i8> %a, <6 x i8> %b)
  store <6 x i8> %s, ptr %o, align 1
  ret void
}

define void @slt_6xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <6 x i16>, ptr %p, align 1
  %b = load <6 x i16>, ptr %q, align 1
  %c = icmp slt <6 x i16> %a, %b
  %s = select <6 x i1> %c, <6 x i16> %a, <6 x i16> %b
  store <6 x i16> %s, ptr %o, align 1
  ret void
}

define void @ugt_6xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <6 x i16>, ptr %p, align 1
  %b = load <6 x i16>, ptr %q, align 1
  %c = icmp ugt <6 x i16> %a, %b
  %s = select <6 x i1> %c, <6 x i16> %a, <6 x i16> %b
  store <6 x i16> %s, ptr %o, align 1
  ret void
}

define void @smin_6xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <6 x i16>, ptr %p, align 1
  %b = load <6 x i16>, ptr %q, align 1
  %s = call <6 x i16> @llvm.smin.v6i16(<6 x i16> %a, <6 x i16> %b)
  store <6 x i16> %s, ptr %o, align 1
  ret void
}

define void @umax_6xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <6 x i16>, ptr %p, align 1
  %b = load <6 x i16>, ptr %q, align 1
  %s = call <6 x i16> @llvm.umax.v6i16(<6 x i16> %a, <6 x i16> %b)
  store <6 x i16> %s, ptr %o, align 1
  ret void
}

define void @slt_7xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <7 x i8>, ptr %p, align 1
  %b = load <7 x i8>, ptr %q, align 1
  %c = icmp slt <7 x i8> %a, %b
  %s = select <7 x i1> %c, <7 x i8> %a, <7 x i8> %b
  store <7 x i8> %s, ptr %o, align 1
  ret void
}

define void @ugt_7xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <7 x i8>, ptr %p, align 1
  %b = load <7 x i8>, ptr %q, align 1
  %c = icmp ugt <7 x i8> %a, %b
  %s = select <7 x i1> %c, <7 x i8> %a, <7 x i8> %b
  store <7 x i8> %s, ptr %o, align 1
  ret void
}

define void @smin_7xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <7 x i8>, ptr %p, align 1
  %b = load <7 x i8>, ptr %q, align 1
  %s = call <7 x i8> @llvm.smin.v7i8(<7 x i8> %a, <7 x i8> %b)
  store <7 x i8> %s, ptr %o, align 1
  ret void
}

define void @umax_7xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <7 x i8>, ptr %p, align 1
  %b = load <7 x i8>, ptr %q, align 1
  %s = call <7 x i8> @llvm.umax.v7i8(<7 x i8> %a, <7 x i8> %b)
  store <7 x i8> %s, ptr %o, align 1
  ret void
}

define void @slt_7xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <7 x i16>, ptr %p, align 1
  %b = load <7 x i16>, ptr %q, align 1
  %c = icmp slt <7 x i16> %a, %b
  %s = select <7 x i1> %c, <7 x i16> %a, <7 x i16> %b
  store <7 x i16> %s, ptr %o, align 1
  ret void
}

define void @ugt_7xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <7 x i16>, ptr %p, align 1
  %b = load <7 x i16>, ptr %q, align 1
  %c = icmp ugt <7 x i16> %a, %b
  %s = select <7 x i1> %c, <7 x i16> %a, <7 x i16> %b
  store <7 x i16> %s, ptr %o, align 1
  ret void
}

define void @smin_7xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <7 x i16>, ptr %p, align 1
  %b = load <7 x i16>, ptr %q, align 1
  %s = call <7 x i16> @llvm.smin.v7i16(<7 x i16> %a, <7 x i16> %b)
  store <7 x i16> %s, ptr %o, align 1
  ret void
}

define void @umax_7xi16_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <7 x i16>, ptr %p, align 1
  %b = load <7 x i16>, ptr %q, align 1
  %s = call <7 x i16> @llvm.umax.v7i16(<7 x i16> %a, <7 x i16> %b)
  store <7 x i16> %s, ptr %o, align 1
  ret void
}

define void @slt_12xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <12 x i8>, ptr %p, align 1
  %b = load <12 x i8>, ptr %q, align 1
  %c = icmp slt <12 x i8> %a, %b
  %s = select <12 x i1> %c, <12 x i8> %a, <12 x i8> %b
  store <12 x i8> %s, ptr %o, align 1
  ret void
}

define void @ugt_12xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <12 x i8>, ptr %p, align 1
  %b = load <12 x i8>, ptr %q, align 1
  %c = icmp ugt <12 x i8> %a, %b
  %s = select <12 x i1> %c, <12 x i8> %a, <12 x i8> %b
  store <12 x i8> %s, ptr %o, align 1
  ret void
}

define void @smin_12xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <12 x i8>, ptr %p, align 1
  %b = load <12 x i8>, ptr %q, align 1
  %s = call <12 x i8> @llvm.smin.v12i8(<12 x i8> %a, <12 x i8> %b)
  store <12 x i8> %s, ptr %o, align 1
  ret void
}

define void @umax_12xi8_sse41(ptr %p, ptr %q, ptr %o) #1 {
  %a = load <12 x i8>, ptr %p, align 1
  %b = load <12 x i8>, ptr %q, align 1
  %s = call <12 x i8> @llvm.umax.v12i8(<12 x i8> %a, <12 x i8> %b)
  store <12 x i8> %s, ptr %o, align 1
  ret void
}

define void @slt_3xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <3 x i16>, ptr %p, align 1
  %b = load <3 x i16>, ptr %q, align 1
  %c = icmp slt <3 x i16> %a, %b
  %s = select <3 x i1> %c, <3 x i16> %a, <3 x i16> %b
  store <3 x i16> %s, ptr %o, align 1
  ret void
}

define void @ugt_3xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <3 x i16>, ptr %p, align 1
  %b = load <3 x i16>, ptr %q, align 1
  %c = icmp ugt <3 x i16> %a, %b
  %s = select <3 x i1> %c, <3 x i16> %a, <3 x i16> %b
  store <3 x i16> %s, ptr %o, align 1
  ret void
}

define void @smin_3xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <3 x i16>, ptr %p, align 1
  %b = load <3 x i16>, ptr %q, align 1
  %s = call <3 x i16> @llvm.smin.v3i16(<3 x i16> %a, <3 x i16> %b)
  store <3 x i16> %s, ptr %o, align 1
  ret void
}

define void @umax_3xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <3 x i16>, ptr %p, align 1
  %b = load <3 x i16>, ptr %q, align 1
  %s = call <3 x i16> @llvm.umax.v3i16(<3 x i16> %a, <3 x i16> %b)
  store <3 x i16> %s, ptr %o, align 1
  ret void
}

define void @slt_3xi32_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %c = icmp slt <3 x i32> %a, %b
  %s = select <3 x i1> %c, <3 x i32> %a, <3 x i32> %b
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

define void @ugt_3xi32_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %c = icmp ugt <3 x i32> %a, %b
  %s = select <3 x i1> %c, <3 x i32> %a, <3 x i32> %b
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

define void @smin_3xi32_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %s = call <3 x i32> @llvm.smin.v3i32(<3 x i32> %a, <3 x i32> %b)
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

define void @umax_3xi32_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <3 x i32>, ptr %p, align 1
  %b = load <3 x i32>, ptr %q, align 1
  %s = call <3 x i32> @llvm.umax.v3i32(<3 x i32> %a, <3 x i32> %b)
  store <3 x i32> %s, ptr %o, align 1
  ret void
}

define void @slt_5xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <5 x i8>, ptr %p, align 1
  %b = load <5 x i8>, ptr %q, align 1
  %c = icmp slt <5 x i8> %a, %b
  %s = select <5 x i1> %c, <5 x i8> %a, <5 x i8> %b
  store <5 x i8> %s, ptr %o, align 1
  ret void
}

define void @ugt_5xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <5 x i8>, ptr %p, align 1
  %b = load <5 x i8>, ptr %q, align 1
  %c = icmp ugt <5 x i8> %a, %b
  %s = select <5 x i1> %c, <5 x i8> %a, <5 x i8> %b
  store <5 x i8> %s, ptr %o, align 1
  ret void
}

define void @smin_5xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <5 x i8>, ptr %p, align 1
  %b = load <5 x i8>, ptr %q, align 1
  %s = call <5 x i8> @llvm.smin.v5i8(<5 x i8> %a, <5 x i8> %b)
  store <5 x i8> %s, ptr %o, align 1
  ret void
}

define void @umax_5xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <5 x i8>, ptr %p, align 1
  %b = load <5 x i8>, ptr %q, align 1
  %s = call <5 x i8> @llvm.umax.v5i8(<5 x i8> %a, <5 x i8> %b)
  store <5 x i8> %s, ptr %o, align 1
  ret void
}

define void @slt_5xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <5 x i16>, ptr %p, align 1
  %b = load <5 x i16>, ptr %q, align 1
  %c = icmp slt <5 x i16> %a, %b
  %s = select <5 x i1> %c, <5 x i16> %a, <5 x i16> %b
  store <5 x i16> %s, ptr %o, align 1
  ret void
}

define void @ugt_5xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <5 x i16>, ptr %p, align 1
  %b = load <5 x i16>, ptr %q, align 1
  %c = icmp ugt <5 x i16> %a, %b
  %s = select <5 x i1> %c, <5 x i16> %a, <5 x i16> %b
  store <5 x i16> %s, ptr %o, align 1
  ret void
}

define void @smin_5xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <5 x i16>, ptr %p, align 1
  %b = load <5 x i16>, ptr %q, align 1
  %s = call <5 x i16> @llvm.smin.v5i16(<5 x i16> %a, <5 x i16> %b)
  store <5 x i16> %s, ptr %o, align 1
  ret void
}

define void @umax_5xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <5 x i16>, ptr %p, align 1
  %b = load <5 x i16>, ptr %q, align 1
  %s = call <5 x i16> @llvm.umax.v5i16(<5 x i16> %a, <5 x i16> %b)
  store <5 x i16> %s, ptr %o, align 1
  ret void
}

define void @slt_6xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <6 x i8>, ptr %p, align 1
  %b = load <6 x i8>, ptr %q, align 1
  %c = icmp slt <6 x i8> %a, %b
  %s = select <6 x i1> %c, <6 x i8> %a, <6 x i8> %b
  store <6 x i8> %s, ptr %o, align 1
  ret void
}

define void @ugt_6xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <6 x i8>, ptr %p, align 1
  %b = load <6 x i8>, ptr %q, align 1
  %c = icmp ugt <6 x i8> %a, %b
  %s = select <6 x i1> %c, <6 x i8> %a, <6 x i8> %b
  store <6 x i8> %s, ptr %o, align 1
  ret void
}

define void @smin_6xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <6 x i8>, ptr %p, align 1
  %b = load <6 x i8>, ptr %q, align 1
  %s = call <6 x i8> @llvm.smin.v6i8(<6 x i8> %a, <6 x i8> %b)
  store <6 x i8> %s, ptr %o, align 1
  ret void
}

define void @umax_6xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <6 x i8>, ptr %p, align 1
  %b = load <6 x i8>, ptr %q, align 1
  %s = call <6 x i8> @llvm.umax.v6i8(<6 x i8> %a, <6 x i8> %b)
  store <6 x i8> %s, ptr %o, align 1
  ret void
}

define void @slt_6xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <6 x i16>, ptr %p, align 1
  %b = load <6 x i16>, ptr %q, align 1
  %c = icmp slt <6 x i16> %a, %b
  %s = select <6 x i1> %c, <6 x i16> %a, <6 x i16> %b
  store <6 x i16> %s, ptr %o, align 1
  ret void
}

define void @ugt_6xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <6 x i16>, ptr %p, align 1
  %b = load <6 x i16>, ptr %q, align 1
  %c = icmp ugt <6 x i16> %a, %b
  %s = select <6 x i1> %c, <6 x i16> %a, <6 x i16> %b
  store <6 x i16> %s, ptr %o, align 1
  ret void
}

define void @smin_6xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <6 x i16>, ptr %p, align 1
  %b = load <6 x i16>, ptr %q, align 1
  %s = call <6 x i16> @llvm.smin.v6i16(<6 x i16> %a, <6 x i16> %b)
  store <6 x i16> %s, ptr %o, align 1
  ret void
}

define void @umax_6xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <6 x i16>, ptr %p, align 1
  %b = load <6 x i16>, ptr %q, align 1
  %s = call <6 x i16> @llvm.umax.v6i16(<6 x i16> %a, <6 x i16> %b)
  store <6 x i16> %s, ptr %o, align 1
  ret void
}

define void @slt_7xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <7 x i8>, ptr %p, align 1
  %b = load <7 x i8>, ptr %q, align 1
  %c = icmp slt <7 x i8> %a, %b
  %s = select <7 x i1> %c, <7 x i8> %a, <7 x i8> %b
  store <7 x i8> %s, ptr %o, align 1
  ret void
}

define void @ugt_7xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <7 x i8>, ptr %p, align 1
  %b = load <7 x i8>, ptr %q, align 1
  %c = icmp ugt <7 x i8> %a, %b
  %s = select <7 x i1> %c, <7 x i8> %a, <7 x i8> %b
  store <7 x i8> %s, ptr %o, align 1
  ret void
}

define void @smin_7xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <7 x i8>, ptr %p, align 1
  %b = load <7 x i8>, ptr %q, align 1
  %s = call <7 x i8> @llvm.smin.v7i8(<7 x i8> %a, <7 x i8> %b)
  store <7 x i8> %s, ptr %o, align 1
  ret void
}

define void @umax_7xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <7 x i8>, ptr %p, align 1
  %b = load <7 x i8>, ptr %q, align 1
  %s = call <7 x i8> @llvm.umax.v7i8(<7 x i8> %a, <7 x i8> %b)
  store <7 x i8> %s, ptr %o, align 1
  ret void
}

define void @slt_7xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <7 x i16>, ptr %p, align 1
  %b = load <7 x i16>, ptr %q, align 1
  %c = icmp slt <7 x i16> %a, %b
  %s = select <7 x i1> %c, <7 x i16> %a, <7 x i16> %b
  store <7 x i16> %s, ptr %o, align 1
  ret void
}

define void @ugt_7xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <7 x i16>, ptr %p, align 1
  %b = load <7 x i16>, ptr %q, align 1
  %c = icmp ugt <7 x i16> %a, %b
  %s = select <7 x i1> %c, <7 x i16> %a, <7 x i16> %b
  store <7 x i16> %s, ptr %o, align 1
  ret void
}

define void @smin_7xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <7 x i16>, ptr %p, align 1
  %b = load <7 x i16>, ptr %q, align 1
  %s = call <7 x i16> @llvm.smin.v7i16(<7 x i16> %a, <7 x i16> %b)
  store <7 x i16> %s, ptr %o, align 1
  ret void
}

define void @umax_7xi16_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <7 x i16>, ptr %p, align 1
  %b = load <7 x i16>, ptr %q, align 1
  %s = call <7 x i16> @llvm.umax.v7i16(<7 x i16> %a, <7 x i16> %b)
  store <7 x i16> %s, ptr %o, align 1
  ret void
}

define void @slt_12xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <12 x i8>, ptr %p, align 1
  %b = load <12 x i8>, ptr %q, align 1
  %c = icmp slt <12 x i8> %a, %b
  %s = select <12 x i1> %c, <12 x i8> %a, <12 x i8> %b
  store <12 x i8> %s, ptr %o, align 1
  ret void
}

define void @ugt_12xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <12 x i8>, ptr %p, align 1
  %b = load <12 x i8>, ptr %q, align 1
  %c = icmp ugt <12 x i8> %a, %b
  %s = select <12 x i1> %c, <12 x i8> %a, <12 x i8> %b
  store <12 x i8> %s, ptr %o, align 1
  ret void
}

define void @smin_12xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <12 x i8>, ptr %p, align 1
  %b = load <12 x i8>, ptr %q, align 1
  %s = call <12 x i8> @llvm.smin.v12i8(<12 x i8> %a, <12 x i8> %b)
  store <12 x i8> %s, ptr %o, align 1
  ret void
}

define void @umax_12xi8_avx2(ptr %p, ptr %q, ptr %o) #2 {
  %a = load <12 x i8>, ptr %p, align 1
  %b = load <12 x i8>, ptr %q, align 1
  %s = call <12 x i8> @llvm.umax.v12i8(<12 x i8> %a, <12 x i8> %b)
  store <12 x i8> %s, ptr %o, align 1
  ret void
}

attributes #0 = { nounwind "target-cpu"="x86-64" }
attributes #1 = { nounwind "target-cpu"="x86-64-v2" }
attributes #2 = { nounwind "target-cpu"="x86-64-v3" }
