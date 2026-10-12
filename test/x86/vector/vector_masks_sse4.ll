; vector_masks.ll compiled for nehalem (SSE4.2, no AVX): packed 64-bit
; compares and pblendvb; vector_masks_check.ll runs them.

define void @icmp_eq_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r0 = load <16 x i8>, ptr %in2, align 1
  %m = and <16 x i8> %a, splat (i8 7)
  %b = xor <16 x i8> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i8> %b, <16 x i8> %a
  %c = icmp eq <16 x i8> %a, %b
  %s = select <16 x i1> %c, <16 x i8> %a, <16 x i8> %b
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_ne_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r0 = load <16 x i8>, ptr %in2, align 1
  %m = and <16 x i8> %a, splat (i8 7)
  %b = xor <16 x i8> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i8> %b, <16 x i8> %a
  %c = icmp ne <16 x i8> %a, %b
  %s = select <16 x i1> %c, <16 x i8> %a, <16 x i8> %b
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_sgt_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r0 = load <16 x i8>, ptr %in2, align 1
  %m = and <16 x i8> %a, splat (i8 7)
  %b = xor <16 x i8> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i8> %b, <16 x i8> %a
  %c = icmp sgt <16 x i8> %a, %b
  %s = select <16 x i1> %c, <16 x i8> %a, <16 x i8> %b
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_sge_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r0 = load <16 x i8>, ptr %in2, align 1
  %m = and <16 x i8> %a, splat (i8 7)
  %b = xor <16 x i8> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i8> %b, <16 x i8> %a
  %c = icmp sge <16 x i8> %a, %b
  %s = select <16 x i1> %c, <16 x i8> %a, <16 x i8> %b
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_slt_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r0 = load <16 x i8>, ptr %in2, align 1
  %m = and <16 x i8> %a, splat (i8 7)
  %b = xor <16 x i8> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i8> %b, <16 x i8> %a
  %c = icmp slt <16 x i8> %a, %b
  %s = select <16 x i1> %c, <16 x i8> %a, <16 x i8> %b
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_sle_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r0 = load <16 x i8>, ptr %in2, align 1
  %m = and <16 x i8> %a, splat (i8 7)
  %b = xor <16 x i8> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i8> %b, <16 x i8> %a
  %c = icmp sle <16 x i8> %a, %b
  %s = select <16 x i1> %c, <16 x i8> %a, <16 x i8> %b
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_ugt_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r0 = load <16 x i8>, ptr %in2, align 1
  %m = and <16 x i8> %a, splat (i8 7)
  %b = xor <16 x i8> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i8> %b, <16 x i8> %a
  %c = icmp ugt <16 x i8> %a, %b
  %s = select <16 x i1> %c, <16 x i8> %a, <16 x i8> %b
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_uge_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r0 = load <16 x i8>, ptr %in2, align 1
  %m = and <16 x i8> %a, splat (i8 7)
  %b = xor <16 x i8> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i8> %b, <16 x i8> %a
  %c = icmp uge <16 x i8> %a, %b
  %s = select <16 x i1> %c, <16 x i8> %a, <16 x i8> %b
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_ult_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r0 = load <16 x i8>, ptr %in2, align 1
  %m = and <16 x i8> %a, splat (i8 7)
  %b = xor <16 x i8> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i8> %b, <16 x i8> %a
  %c = icmp ult <16 x i8> %a, %b
  %s = select <16 x i1> %c, <16 x i8> %a, <16 x i8> %b
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_ule_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %r0 = load <16 x i8>, ptr %in2, align 1
  %m = and <16 x i8> %a, splat (i8 7)
  %b = xor <16 x i8> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i8> %b, <16 x i8> %a
  %c = icmp ule <16 x i8> %a, %b
  %s = select <16 x i1> %c, <16 x i8> %a, <16 x i8> %b
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_eq_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r0 = load <8 x i16>, ptr %in2, align 1
  %m = and <8 x i16> %a, splat (i16 7)
  %b = xor <8 x i16> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i16> %b, <8 x i16> %a
  %c = icmp eq <8 x i16> %a, %b
  %s = select <8 x i1> %c, <8 x i16> %a, <8 x i16> %b
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_ne_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r0 = load <8 x i16>, ptr %in2, align 1
  %m = and <8 x i16> %a, splat (i16 7)
  %b = xor <8 x i16> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i16> %b, <8 x i16> %a
  %c = icmp ne <8 x i16> %a, %b
  %s = select <8 x i1> %c, <8 x i16> %a, <8 x i16> %b
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_sgt_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r0 = load <8 x i16>, ptr %in2, align 1
  %m = and <8 x i16> %a, splat (i16 7)
  %b = xor <8 x i16> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i16> %b, <8 x i16> %a
  %c = icmp sgt <8 x i16> %a, %b
  %s = select <8 x i1> %c, <8 x i16> %a, <8 x i16> %b
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_sge_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r0 = load <8 x i16>, ptr %in2, align 1
  %m = and <8 x i16> %a, splat (i16 7)
  %b = xor <8 x i16> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i16> %b, <8 x i16> %a
  %c = icmp sge <8 x i16> %a, %b
  %s = select <8 x i1> %c, <8 x i16> %a, <8 x i16> %b
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_slt_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r0 = load <8 x i16>, ptr %in2, align 1
  %m = and <8 x i16> %a, splat (i16 7)
  %b = xor <8 x i16> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i16> %b, <8 x i16> %a
  %c = icmp slt <8 x i16> %a, %b
  %s = select <8 x i1> %c, <8 x i16> %a, <8 x i16> %b
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_sle_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r0 = load <8 x i16>, ptr %in2, align 1
  %m = and <8 x i16> %a, splat (i16 7)
  %b = xor <8 x i16> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i16> %b, <8 x i16> %a
  %c = icmp sle <8 x i16> %a, %b
  %s = select <8 x i1> %c, <8 x i16> %a, <8 x i16> %b
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_ugt_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r0 = load <8 x i16>, ptr %in2, align 1
  %m = and <8 x i16> %a, splat (i16 7)
  %b = xor <8 x i16> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i16> %b, <8 x i16> %a
  %c = icmp ugt <8 x i16> %a, %b
  %s = select <8 x i1> %c, <8 x i16> %a, <8 x i16> %b
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_uge_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r0 = load <8 x i16>, ptr %in2, align 1
  %m = and <8 x i16> %a, splat (i16 7)
  %b = xor <8 x i16> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i16> %b, <8 x i16> %a
  %c = icmp uge <8 x i16> %a, %b
  %s = select <8 x i1> %c, <8 x i16> %a, <8 x i16> %b
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_ult_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r0 = load <8 x i16>, ptr %in2, align 1
  %m = and <8 x i16> %a, splat (i16 7)
  %b = xor <8 x i16> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i16> %b, <8 x i16> %a
  %c = icmp ult <8 x i16> %a, %b
  %s = select <8 x i1> %c, <8 x i16> %a, <8 x i16> %b
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_ule_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %r0 = load <8 x i16>, ptr %in2, align 1
  %m = and <8 x i16> %a, splat (i16 7)
  %b = xor <8 x i16> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i16> %b, <8 x i16> %a
  %c = icmp ule <8 x i16> %a, %b
  %s = select <8 x i1> %c, <8 x i16> %a, <8 x i16> %b
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_eq_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r0 = load <4 x i32>, ptr %in2, align 1
  %m = and <4 x i32> %a, splat (i32 7)
  %b = xor <4 x i32> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i32> %b, <4 x i32> %a
  %c = icmp eq <4 x i32> %a, %b
  %s = select <4 x i1> %c, <4 x i32> %a, <4 x i32> %b
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_ne_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r0 = load <4 x i32>, ptr %in2, align 1
  %m = and <4 x i32> %a, splat (i32 7)
  %b = xor <4 x i32> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i32> %b, <4 x i32> %a
  %c = icmp ne <4 x i32> %a, %b
  %s = select <4 x i1> %c, <4 x i32> %a, <4 x i32> %b
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_sgt_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r0 = load <4 x i32>, ptr %in2, align 1
  %m = and <4 x i32> %a, splat (i32 7)
  %b = xor <4 x i32> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i32> %b, <4 x i32> %a
  %c = icmp sgt <4 x i32> %a, %b
  %s = select <4 x i1> %c, <4 x i32> %a, <4 x i32> %b
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_sge_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r0 = load <4 x i32>, ptr %in2, align 1
  %m = and <4 x i32> %a, splat (i32 7)
  %b = xor <4 x i32> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i32> %b, <4 x i32> %a
  %c = icmp sge <4 x i32> %a, %b
  %s = select <4 x i1> %c, <4 x i32> %a, <4 x i32> %b
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_slt_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r0 = load <4 x i32>, ptr %in2, align 1
  %m = and <4 x i32> %a, splat (i32 7)
  %b = xor <4 x i32> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i32> %b, <4 x i32> %a
  %c = icmp slt <4 x i32> %a, %b
  %s = select <4 x i1> %c, <4 x i32> %a, <4 x i32> %b
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_sle_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r0 = load <4 x i32>, ptr %in2, align 1
  %m = and <4 x i32> %a, splat (i32 7)
  %b = xor <4 x i32> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i32> %b, <4 x i32> %a
  %c = icmp sle <4 x i32> %a, %b
  %s = select <4 x i1> %c, <4 x i32> %a, <4 x i32> %b
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_ugt_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r0 = load <4 x i32>, ptr %in2, align 1
  %m = and <4 x i32> %a, splat (i32 7)
  %b = xor <4 x i32> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i32> %b, <4 x i32> %a
  %c = icmp ugt <4 x i32> %a, %b
  %s = select <4 x i1> %c, <4 x i32> %a, <4 x i32> %b
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_uge_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r0 = load <4 x i32>, ptr %in2, align 1
  %m = and <4 x i32> %a, splat (i32 7)
  %b = xor <4 x i32> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i32> %b, <4 x i32> %a
  %c = icmp uge <4 x i32> %a, %b
  %s = select <4 x i1> %c, <4 x i32> %a, <4 x i32> %b
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_ult_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r0 = load <4 x i32>, ptr %in2, align 1
  %m = and <4 x i32> %a, splat (i32 7)
  %b = xor <4 x i32> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i32> %b, <4 x i32> %a
  %c = icmp ult <4 x i32> %a, %b
  %s = select <4 x i1> %c, <4 x i32> %a, <4 x i32> %b
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_ule_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %r0 = load <4 x i32>, ptr %in2, align 1
  %m = and <4 x i32> %a, splat (i32 7)
  %b = xor <4 x i32> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i32> %b, <4 x i32> %a
  %c = icmp ule <4 x i32> %a, %b
  %s = select <4 x i1> %c, <4 x i32> %a, <4 x i32> %b
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_eq_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r0 = load <8 x i32>, ptr %in2, align 1
  %m = and <8 x i32> %a, splat (i32 7)
  %b = xor <8 x i32> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i32> %b, <8 x i32> %a
  %c = icmp eq <8 x i32> %a, %b
  %s = select <8 x i1> %c, <8 x i32> %a, <8 x i32> %b
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_ne_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r0 = load <8 x i32>, ptr %in2, align 1
  %m = and <8 x i32> %a, splat (i32 7)
  %b = xor <8 x i32> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i32> %b, <8 x i32> %a
  %c = icmp ne <8 x i32> %a, %b
  %s = select <8 x i1> %c, <8 x i32> %a, <8 x i32> %b
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_sgt_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r0 = load <8 x i32>, ptr %in2, align 1
  %m = and <8 x i32> %a, splat (i32 7)
  %b = xor <8 x i32> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i32> %b, <8 x i32> %a
  %c = icmp sgt <8 x i32> %a, %b
  %s = select <8 x i1> %c, <8 x i32> %a, <8 x i32> %b
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_sge_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r0 = load <8 x i32>, ptr %in2, align 1
  %m = and <8 x i32> %a, splat (i32 7)
  %b = xor <8 x i32> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i32> %b, <8 x i32> %a
  %c = icmp sge <8 x i32> %a, %b
  %s = select <8 x i1> %c, <8 x i32> %a, <8 x i32> %b
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_slt_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r0 = load <8 x i32>, ptr %in2, align 1
  %m = and <8 x i32> %a, splat (i32 7)
  %b = xor <8 x i32> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i32> %b, <8 x i32> %a
  %c = icmp slt <8 x i32> %a, %b
  %s = select <8 x i1> %c, <8 x i32> %a, <8 x i32> %b
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_sle_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r0 = load <8 x i32>, ptr %in2, align 1
  %m = and <8 x i32> %a, splat (i32 7)
  %b = xor <8 x i32> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i32> %b, <8 x i32> %a
  %c = icmp sle <8 x i32> %a, %b
  %s = select <8 x i1> %c, <8 x i32> %a, <8 x i32> %b
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_ugt_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r0 = load <8 x i32>, ptr %in2, align 1
  %m = and <8 x i32> %a, splat (i32 7)
  %b = xor <8 x i32> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i32> %b, <8 x i32> %a
  %c = icmp ugt <8 x i32> %a, %b
  %s = select <8 x i1> %c, <8 x i32> %a, <8 x i32> %b
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_uge_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r0 = load <8 x i32>, ptr %in2, align 1
  %m = and <8 x i32> %a, splat (i32 7)
  %b = xor <8 x i32> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i32> %b, <8 x i32> %a
  %c = icmp uge <8 x i32> %a, %b
  %s = select <8 x i1> %c, <8 x i32> %a, <8 x i32> %b
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_ult_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r0 = load <8 x i32>, ptr %in2, align 1
  %m = and <8 x i32> %a, splat (i32 7)
  %b = xor <8 x i32> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i32> %b, <8 x i32> %a
  %c = icmp ult <8 x i32> %a, %b
  %s = select <8 x i1> %c, <8 x i32> %a, <8 x i32> %b
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_ule_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %r0 = load <8 x i32>, ptr %in2, align 1
  %m = and <8 x i32> %a, splat (i32 7)
  %b = xor <8 x i32> %r0, %m
  %b2 = select <8 x i1> splat (i1 true), <8 x i32> %b, <8 x i32> %a
  %c = icmp ule <8 x i32> %a, %b
  %s = select <8 x i1> %c, <8 x i32> %a, <8 x i32> %b
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmp_eq_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r0 = load <32 x i8>, ptr %in2, align 1
  %m = and <32 x i8> %a, splat (i8 7)
  %b = xor <32 x i8> %r0, %m
  %b2 = select <32 x i1> splat (i1 true), <32 x i8> %b, <32 x i8> %a
  %c = icmp eq <32 x i8> %a, %b
  %s = select <32 x i1> %c, <32 x i8> %a, <32 x i8> %b
  store <32 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_ne_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r0 = load <32 x i8>, ptr %in2, align 1
  %m = and <32 x i8> %a, splat (i8 7)
  %b = xor <32 x i8> %r0, %m
  %b2 = select <32 x i1> splat (i1 true), <32 x i8> %b, <32 x i8> %a
  %c = icmp ne <32 x i8> %a, %b
  %s = select <32 x i1> %c, <32 x i8> %a, <32 x i8> %b
  store <32 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_sgt_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r0 = load <32 x i8>, ptr %in2, align 1
  %m = and <32 x i8> %a, splat (i8 7)
  %b = xor <32 x i8> %r0, %m
  %b2 = select <32 x i1> splat (i1 true), <32 x i8> %b, <32 x i8> %a
  %c = icmp sgt <32 x i8> %a, %b
  %s = select <32 x i1> %c, <32 x i8> %a, <32 x i8> %b
  store <32 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_sge_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r0 = load <32 x i8>, ptr %in2, align 1
  %m = and <32 x i8> %a, splat (i8 7)
  %b = xor <32 x i8> %r0, %m
  %b2 = select <32 x i1> splat (i1 true), <32 x i8> %b, <32 x i8> %a
  %c = icmp sge <32 x i8> %a, %b
  %s = select <32 x i1> %c, <32 x i8> %a, <32 x i8> %b
  store <32 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_slt_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r0 = load <32 x i8>, ptr %in2, align 1
  %m = and <32 x i8> %a, splat (i8 7)
  %b = xor <32 x i8> %r0, %m
  %b2 = select <32 x i1> splat (i1 true), <32 x i8> %b, <32 x i8> %a
  %c = icmp slt <32 x i8> %a, %b
  %s = select <32 x i1> %c, <32 x i8> %a, <32 x i8> %b
  store <32 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_sle_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r0 = load <32 x i8>, ptr %in2, align 1
  %m = and <32 x i8> %a, splat (i8 7)
  %b = xor <32 x i8> %r0, %m
  %b2 = select <32 x i1> splat (i1 true), <32 x i8> %b, <32 x i8> %a
  %c = icmp sle <32 x i8> %a, %b
  %s = select <32 x i1> %c, <32 x i8> %a, <32 x i8> %b
  store <32 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_ugt_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r0 = load <32 x i8>, ptr %in2, align 1
  %m = and <32 x i8> %a, splat (i8 7)
  %b = xor <32 x i8> %r0, %m
  %b2 = select <32 x i1> splat (i1 true), <32 x i8> %b, <32 x i8> %a
  %c = icmp ugt <32 x i8> %a, %b
  %s = select <32 x i1> %c, <32 x i8> %a, <32 x i8> %b
  store <32 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_uge_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r0 = load <32 x i8>, ptr %in2, align 1
  %m = and <32 x i8> %a, splat (i8 7)
  %b = xor <32 x i8> %r0, %m
  %b2 = select <32 x i1> splat (i1 true), <32 x i8> %b, <32 x i8> %a
  %c = icmp uge <32 x i8> %a, %b
  %s = select <32 x i1> %c, <32 x i8> %a, <32 x i8> %b
  store <32 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_ult_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r0 = load <32 x i8>, ptr %in2, align 1
  %m = and <32 x i8> %a, splat (i8 7)
  %b = xor <32 x i8> %r0, %m
  %b2 = select <32 x i1> splat (i1 true), <32 x i8> %b, <32 x i8> %a
  %c = icmp ult <32 x i8> %a, %b
  %s = select <32 x i1> %c, <32 x i8> %a, <32 x i8> %b
  store <32 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_ule_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %r0 = load <32 x i8>, ptr %in2, align 1
  %m = and <32 x i8> %a, splat (i8 7)
  %b = xor <32 x i8> %r0, %m
  %b2 = select <32 x i1> splat (i1 true), <32 x i8> %b, <32 x i8> %a
  %c = icmp ule <32 x i8> %a, %b
  %s = select <32 x i1> %c, <32 x i8> %a, <32 x i8> %b
  store <32 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmp_eq_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r0 = load <16 x i16>, ptr %in2, align 1
  %m = and <16 x i16> %a, splat (i16 7)
  %b = xor <16 x i16> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i16> %b, <16 x i16> %a
  %c = icmp eq <16 x i16> %a, %b
  %s = select <16 x i1> %c, <16 x i16> %a, <16 x i16> %b
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_ne_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r0 = load <16 x i16>, ptr %in2, align 1
  %m = and <16 x i16> %a, splat (i16 7)
  %b = xor <16 x i16> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i16> %b, <16 x i16> %a
  %c = icmp ne <16 x i16> %a, %b
  %s = select <16 x i1> %c, <16 x i16> %a, <16 x i16> %b
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_sgt_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r0 = load <16 x i16>, ptr %in2, align 1
  %m = and <16 x i16> %a, splat (i16 7)
  %b = xor <16 x i16> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i16> %b, <16 x i16> %a
  %c = icmp sgt <16 x i16> %a, %b
  %s = select <16 x i1> %c, <16 x i16> %a, <16 x i16> %b
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_sge_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r0 = load <16 x i16>, ptr %in2, align 1
  %m = and <16 x i16> %a, splat (i16 7)
  %b = xor <16 x i16> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i16> %b, <16 x i16> %a
  %c = icmp sge <16 x i16> %a, %b
  %s = select <16 x i1> %c, <16 x i16> %a, <16 x i16> %b
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_slt_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r0 = load <16 x i16>, ptr %in2, align 1
  %m = and <16 x i16> %a, splat (i16 7)
  %b = xor <16 x i16> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i16> %b, <16 x i16> %a
  %c = icmp slt <16 x i16> %a, %b
  %s = select <16 x i1> %c, <16 x i16> %a, <16 x i16> %b
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_sle_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r0 = load <16 x i16>, ptr %in2, align 1
  %m = and <16 x i16> %a, splat (i16 7)
  %b = xor <16 x i16> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i16> %b, <16 x i16> %a
  %c = icmp sle <16 x i16> %a, %b
  %s = select <16 x i1> %c, <16 x i16> %a, <16 x i16> %b
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_ugt_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r0 = load <16 x i16>, ptr %in2, align 1
  %m = and <16 x i16> %a, splat (i16 7)
  %b = xor <16 x i16> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i16> %b, <16 x i16> %a
  %c = icmp ugt <16 x i16> %a, %b
  %s = select <16 x i1> %c, <16 x i16> %a, <16 x i16> %b
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_uge_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r0 = load <16 x i16>, ptr %in2, align 1
  %m = and <16 x i16> %a, splat (i16 7)
  %b = xor <16 x i16> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i16> %b, <16 x i16> %a
  %c = icmp uge <16 x i16> %a, %b
  %s = select <16 x i1> %c, <16 x i16> %a, <16 x i16> %b
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_ult_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r0 = load <16 x i16>, ptr %in2, align 1
  %m = and <16 x i16> %a, splat (i16 7)
  %b = xor <16 x i16> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i16> %b, <16 x i16> %a
  %c = icmp ult <16 x i16> %a, %b
  %s = select <16 x i1> %c, <16 x i16> %a, <16 x i16> %b
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_ule_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %r0 = load <16 x i16>, ptr %in2, align 1
  %m = and <16 x i16> %a, splat (i16 7)
  %b = xor <16 x i16> %r0, %m
  %b2 = select <16 x i1> splat (i1 true), <16 x i16> %b, <16 x i16> %a
  %c = icmp ule <16 x i16> %a, %b
  %s = select <16 x i1> %c, <16 x i16> %a, <16 x i16> %b
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmp_eq_v2i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i64>, ptr %in, align 1
  %r0 = load <2 x i64>, ptr %in2, align 1
  %m = and <2 x i64> %a, splat (i64 7)
  %b = xor <2 x i64> %r0, %m
  %b2 = select <2 x i1> splat (i1 true), <2 x i64> %b, <2 x i64> %a
  %c = icmp eq <2 x i64> %a, %b
  %s = select <2 x i1> %c, <2 x i64> %a, <2 x i64> %b
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_ne_v2i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i64>, ptr %in, align 1
  %r0 = load <2 x i64>, ptr %in2, align 1
  %m = and <2 x i64> %a, splat (i64 7)
  %b = xor <2 x i64> %r0, %m
  %b2 = select <2 x i1> splat (i1 true), <2 x i64> %b, <2 x i64> %a
  %c = icmp ne <2 x i64> %a, %b
  %s = select <2 x i1> %c, <2 x i64> %a, <2 x i64> %b
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_sgt_v2i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i64>, ptr %in, align 1
  %r0 = load <2 x i64>, ptr %in2, align 1
  %m = and <2 x i64> %a, splat (i64 7)
  %b = xor <2 x i64> %r0, %m
  %b2 = select <2 x i1> splat (i1 true), <2 x i64> %b, <2 x i64> %a
  %c = icmp sgt <2 x i64> %a, %b
  %s = select <2 x i1> %c, <2 x i64> %a, <2 x i64> %b
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_sge_v2i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i64>, ptr %in, align 1
  %r0 = load <2 x i64>, ptr %in2, align 1
  %m = and <2 x i64> %a, splat (i64 7)
  %b = xor <2 x i64> %r0, %m
  %b2 = select <2 x i1> splat (i1 true), <2 x i64> %b, <2 x i64> %a
  %c = icmp sge <2 x i64> %a, %b
  %s = select <2 x i1> %c, <2 x i64> %a, <2 x i64> %b
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_slt_v2i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i64>, ptr %in, align 1
  %r0 = load <2 x i64>, ptr %in2, align 1
  %m = and <2 x i64> %a, splat (i64 7)
  %b = xor <2 x i64> %r0, %m
  %b2 = select <2 x i1> splat (i1 true), <2 x i64> %b, <2 x i64> %a
  %c = icmp slt <2 x i64> %a, %b
  %s = select <2 x i1> %c, <2 x i64> %a, <2 x i64> %b
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_sle_v2i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i64>, ptr %in, align 1
  %r0 = load <2 x i64>, ptr %in2, align 1
  %m = and <2 x i64> %a, splat (i64 7)
  %b = xor <2 x i64> %r0, %m
  %b2 = select <2 x i1> splat (i1 true), <2 x i64> %b, <2 x i64> %a
  %c = icmp sle <2 x i64> %a, %b
  %s = select <2 x i1> %c, <2 x i64> %a, <2 x i64> %b
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_ugt_v2i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i64>, ptr %in, align 1
  %r0 = load <2 x i64>, ptr %in2, align 1
  %m = and <2 x i64> %a, splat (i64 7)
  %b = xor <2 x i64> %r0, %m
  %b2 = select <2 x i1> splat (i1 true), <2 x i64> %b, <2 x i64> %a
  %c = icmp ugt <2 x i64> %a, %b
  %s = select <2 x i1> %c, <2 x i64> %a, <2 x i64> %b
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_uge_v2i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i64>, ptr %in, align 1
  %r0 = load <2 x i64>, ptr %in2, align 1
  %m = and <2 x i64> %a, splat (i64 7)
  %b = xor <2 x i64> %r0, %m
  %b2 = select <2 x i1> splat (i1 true), <2 x i64> %b, <2 x i64> %a
  %c = icmp uge <2 x i64> %a, %b
  %s = select <2 x i1> %c, <2 x i64> %a, <2 x i64> %b
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_ult_v2i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i64>, ptr %in, align 1
  %r0 = load <2 x i64>, ptr %in2, align 1
  %m = and <2 x i64> %a, splat (i64 7)
  %b = xor <2 x i64> %r0, %m
  %b2 = select <2 x i1> splat (i1 true), <2 x i64> %b, <2 x i64> %a
  %c = icmp ult <2 x i64> %a, %b
  %s = select <2 x i1> %c, <2 x i64> %a, <2 x i64> %b
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_ule_v2i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <2 x i64>, ptr %in, align 1
  %r0 = load <2 x i64>, ptr %in2, align 1
  %m = and <2 x i64> %a, splat (i64 7)
  %b = xor <2 x i64> %r0, %m
  %b2 = select <2 x i1> splat (i1 true), <2 x i64> %b, <2 x i64> %a
  %c = icmp ule <2 x i64> %a, %b
  %s = select <2 x i1> %c, <2 x i64> %a, <2 x i64> %b
  store <2 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_eq_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r0 = load <4 x i64>, ptr %in2, align 1
  %m = and <4 x i64> %a, splat (i64 7)
  %b = xor <4 x i64> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i64> %b, <4 x i64> %a
  %c = icmp eq <4 x i64> %a, %b
  %s = select <4 x i1> %c, <4 x i64> %a, <4 x i64> %b
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_ne_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r0 = load <4 x i64>, ptr %in2, align 1
  %m = and <4 x i64> %a, splat (i64 7)
  %b = xor <4 x i64> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i64> %b, <4 x i64> %a
  %c = icmp ne <4 x i64> %a, %b
  %s = select <4 x i1> %c, <4 x i64> %a, <4 x i64> %b
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_sgt_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r0 = load <4 x i64>, ptr %in2, align 1
  %m = and <4 x i64> %a, splat (i64 7)
  %b = xor <4 x i64> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i64> %b, <4 x i64> %a
  %c = icmp sgt <4 x i64> %a, %b
  %s = select <4 x i1> %c, <4 x i64> %a, <4 x i64> %b
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_sge_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r0 = load <4 x i64>, ptr %in2, align 1
  %m = and <4 x i64> %a, splat (i64 7)
  %b = xor <4 x i64> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i64> %b, <4 x i64> %a
  %c = icmp sge <4 x i64> %a, %b
  %s = select <4 x i1> %c, <4 x i64> %a, <4 x i64> %b
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_slt_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r0 = load <4 x i64>, ptr %in2, align 1
  %m = and <4 x i64> %a, splat (i64 7)
  %b = xor <4 x i64> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i64> %b, <4 x i64> %a
  %c = icmp slt <4 x i64> %a, %b
  %s = select <4 x i1> %c, <4 x i64> %a, <4 x i64> %b
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_sle_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r0 = load <4 x i64>, ptr %in2, align 1
  %m = and <4 x i64> %a, splat (i64 7)
  %b = xor <4 x i64> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i64> %b, <4 x i64> %a
  %c = icmp sle <4 x i64> %a, %b
  %s = select <4 x i1> %c, <4 x i64> %a, <4 x i64> %b
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_ugt_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r0 = load <4 x i64>, ptr %in2, align 1
  %m = and <4 x i64> %a, splat (i64 7)
  %b = xor <4 x i64> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i64> %b, <4 x i64> %a
  %c = icmp ugt <4 x i64> %a, %b
  %s = select <4 x i1> %c, <4 x i64> %a, <4 x i64> %b
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_uge_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r0 = load <4 x i64>, ptr %in2, align 1
  %m = and <4 x i64> %a, splat (i64 7)
  %b = xor <4 x i64> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i64> %b, <4 x i64> %a
  %c = icmp uge <4 x i64> %a, %b
  %s = select <4 x i1> %c, <4 x i64> %a, <4 x i64> %b
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_ult_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r0 = load <4 x i64>, ptr %in2, align 1
  %m = and <4 x i64> %a, splat (i64 7)
  %b = xor <4 x i64> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i64> %b, <4 x i64> %a
  %c = icmp ult <4 x i64> %a, %b
  %s = select <4 x i1> %c, <4 x i64> %a, <4 x i64> %b
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmp_ule_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %r0 = load <4 x i64>, ptr %in2, align 1
  %m = and <4 x i64> %a, splat (i64 7)
  %b = xor <4 x i64> %r0, %m
  %b2 = select <4 x i1> splat (i1 true), <4 x i64> %b, <4 x i64> %a
  %c = icmp ule <4 x i64> %a, %b
  %s = select <4 x i1> %c, <4 x i64> %a, <4 x i64> %b
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define void @icmpc_ult_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %c = icmp ult <8 x i32> %a, splat (i32 10)
  %s = select <8 x i1> %c, <8 x i32> splat (i32 1), <8 x i32> %a
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmpc_ugt_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %c = icmp ugt <8 x i32> %a, splat (i32 100)
  %s = select <8 x i1> %c, <8 x i32> splat (i32 1), <8 x i32> %a
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmpc_slt_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %c = icmp slt <8 x i32> %a, splat (i32 -5)
  %s = select <8 x i1> %c, <8 x i32> splat (i32 1), <8 x i32> %a
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmpc_eq_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %c = icmp eq <8 x i32> %a, splat (i32 0)
  %s = select <8 x i1> %c, <8 x i32> splat (i32 1), <8 x i32> %a
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmpc_sge_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %c = icmp sge <8 x i32> %a, splat (i32 3)
  %s = select <8 x i1> %c, <8 x i32> splat (i32 1), <8 x i32> %a
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @icmpc_ult_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %c = icmp ult <16 x i8> %a, splat (i8 10)
  %s = select <16 x i1> %c, <16 x i8> splat (i8 1), <16 x i8> %a
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmpc_ugt_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %c = icmp ugt <16 x i8> %a, splat (i8 100)
  %s = select <16 x i1> %c, <16 x i8> splat (i8 1), <16 x i8> %a
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmpc_slt_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %c = icmp slt <16 x i8> %a, splat (i8 -5)
  %s = select <16 x i1> %c, <16 x i8> splat (i8 1), <16 x i8> %a
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmpc_eq_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %c = icmp eq <16 x i8> %a, splat (i8 0)
  %s = select <16 x i1> %c, <16 x i8> splat (i8 1), <16 x i8> %a
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmpc_sge_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %c = icmp sge <16 x i8> %a, splat (i8 3)
  %s = select <16 x i1> %c, <16 x i8> splat (i8 1), <16 x i8> %a
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @icmpc_ult_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %c = icmp ult <16 x i16> %a, splat (i16 10)
  %s = select <16 x i1> %c, <16 x i16> splat (i16 1), <16 x i16> %a
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmpc_ugt_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %c = icmp ugt <16 x i16> %a, splat (i16 100)
  %s = select <16 x i1> %c, <16 x i16> splat (i16 1), <16 x i16> %a
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmpc_slt_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %c = icmp slt <16 x i16> %a, splat (i16 -5)
  %s = select <16 x i1> %c, <16 x i16> splat (i16 1), <16 x i16> %a
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmpc_eq_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %c = icmp eq <16 x i16> %a, splat (i16 0)
  %s = select <16 x i1> %c, <16 x i16> splat (i16 1), <16 x i16> %a
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @icmpc_sge_v16i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i16>, ptr %in, align 1
  %c = icmp sge <16 x i16> %a, splat (i16 3)
  %s = select <16 x i1> %c, <16 x i16> splat (i16 1), <16 x i16> %a
  store <16 x i16> %s, ptr %out, align 1
  ret void
}

define void @fcmp_oeq_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp oeq <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ogt_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp ogt <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_oge_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp oge <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_olt_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp olt <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ole_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp ole <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_one_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp one <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ord_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp ord <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ueq_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp ueq <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ugt_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp ugt <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_uge_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp uge <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ult_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp ult <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ule_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp ule <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_une_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp une <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_uno_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp uno <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_true_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp true <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_false_v4float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i32>, ptr %in, align 1
  %bi = load <4 x i32>, ptr %in2, align 1
  %am = and <4 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <4 x i32> %am to <4 x float>
  %b = bitcast <4 x i32> %bi to <4 x float>
  %b2 = select <4 x i1> splat (i1 true), <4 x float> %b, <4 x float> %a
  %c = fcmp false <4 x float> %a, %b2
  %s = select <4 x i1> %c, <4 x float> %a, <4 x float> %b2
  store <4 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_oeq_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp oeq <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ogt_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp ogt <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_oge_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp oge <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_olt_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp olt <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ole_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp ole <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_one_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp one <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ord_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp ord <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ueq_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp ueq <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ugt_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp ugt <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_uge_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp uge <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ult_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp ult <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ule_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp ule <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_une_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp une <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_uno_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp uno <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_true_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp true <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_false_v2double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <2 x i64>, ptr %in, align 1
  %bi = load <2 x i64>, ptr %in2, align 1
  %am = and <2 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <2 x i64> %am to <2 x double>
  %b = bitcast <2 x i64> %bi to <2 x double>
  %b2 = select <2 x i1> splat (i1 true), <2 x double> %b, <2 x double> %a
  %c = fcmp false <2 x double> %a, %b2
  %s = select <2 x i1> %c, <2 x double> %a, <2 x double> %b2
  store <2 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_oeq_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp oeq <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ogt_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp ogt <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_oge_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp oge <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_olt_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp olt <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ole_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp ole <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_one_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp one <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ord_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp ord <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ueq_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp ueq <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ugt_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp ugt <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_uge_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp uge <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ult_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp ult <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ule_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp ule <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_une_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp une <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_uno_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp uno <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_true_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp true <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_false_v8float(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <8 x i32>, ptr %in, align 1
  %bi = load <8 x i32>, ptr %in2, align 1
  %am = and <8 x i32> %ai, splat (i32 -1056964609)
  %a = bitcast <8 x i32> %am to <8 x float>
  %b = bitcast <8 x i32> %bi to <8 x float>
  %b2 = select <8 x i1> splat (i1 true), <8 x float> %b, <8 x float> %a
  %c = fcmp false <8 x float> %a, %b2
  %s = select <8 x i1> %c, <8 x float> %a, <8 x float> %b2
  store <8 x float> %s, ptr %out, align 1
  ret void
}

define void @fcmp_oeq_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp oeq <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ogt_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp ogt <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_oge_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp oge <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_olt_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp olt <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ole_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp ole <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_one_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp one <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ord_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp ord <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ueq_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp ueq <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ugt_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp ugt <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_uge_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp uge <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ult_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp ult <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_ule_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp ule <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_une_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp une <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_uno_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp uno <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_true_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp true <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @fcmp_false_v4double(ptr %in, ptr %in2, ptr %out) #0 {
  %ai = load <4 x i64>, ptr %in, align 1
  %bi = load <4 x i64>, ptr %in2, align 1
  %am = and <4 x i64> %ai, splat (i64 -4602678819172646913)
  %a = bitcast <4 x i64> %am to <4 x double>
  %b = bitcast <4 x i64> %bi to <4 x double>
  %b2 = select <4 x i1> splat (i1 true), <4 x double> %b, <4 x double> %a
  %c = fcmp false <4 x double> %a, %b2
  %s = select <4 x i1> %c, <4 x double> %a, <4 x double> %b2
  store <4 x double> %s, ptr %out, align 1
  ret void
}

define void @logic_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = load <4 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <4 x i32> %a, %b
  %c2 = icmp ult <4 x i32> %a, splat (i32 50)
  %x = xor <4 x i1> %c1, splat (i1 true)
  %y = and <4 x i1> %x, %c2
  %z = or <4 x i1> %y, %c1
  %w = select <4 x i1> %c2, <4 x i1> %z, <4 x i1> %x
  %s = select <4 x i1> %w, <4 x i32> %a, <4 x i32> %b
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @zext_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = load <4 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <4 x i32> %a, %b
  %c2 = icmp ult <4 x i32> %a, splat (i32 50)
  %y = and <4 x i1> %c1, %c2
  %z = zext <4 x i1> %y to <4 x i32>
  %s = sext <4 x i1> %c1 to <4 x i16>
  store <4 x i32> %z, ptr %out, align 1
  %o = getelementptr i8, ptr %out, i64 16
  store <4 x i16> %s, ptr %o, align 1
  ret void
}

define void @bits_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = load <4 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <4 x i32> %a, %b
  %c2 = icmp ult <4 x i32> %a, splat (i32 50)
  %y = or <4 x i1> %c1, %c2
  %bc = bitcast <4 x i1> %y to i4
  %bz = zext i4 %bc to i64
  store i64 %bz, ptr %out, align 1
  ret void
}

define void @reduce_or_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = load <4 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <4 x i32> %a, %b
  %c2 = icmp ult <4 x i32> %a, splat (i32 50)
  %y = and <4 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.or.v4i1(<4 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @reduce_and_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = load <4 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <4 x i32> %a, %b
  %c2 = icmp ult <4 x i32> %a, splat (i32 50)
  %y = or <4 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @reduce_xor_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = load <4 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <4 x i32> %a, %b
  %c2 = icmp ult <4 x i32> %a, splat (i32 50)
  %y = and <4 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.xor.v4i1(<4 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @extract_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %b = load <4 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <4 x i32> %a, %b
  %c2 = icmp ult <4 x i32> %a, splat (i32 50)
  %y = xor <4 x i1> %c1, %c2
  %l0 = extractelement <4 x i1> %y, i64 0
  %l1 = extractelement <4 x i1> %y, i64 3
  %l = xor i1 %l0, %l1
  %lz = zext i1 %l to i8
  store i8 %lz, ptr %out, align 1
  ret void
}

define void @trunc_v4i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i32>, ptr %in, align 1
  %m = trunc <4 x i32> %a to <4 x i1>
  %b = load <4 x i32>, ptr %in2, align 1
  %s = select <4 x i1> %m, <4 x i32> %a, <4 x i32> %b
  store <4 x i32> %s, ptr %out, align 1
  ret void
}

define void @logic_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = load <8 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <8 x i32> %a, %b
  %c2 = icmp ult <8 x i32> %a, splat (i32 50)
  %x = xor <8 x i1> %c1, splat (i1 true)
  %y = and <8 x i1> %x, %c2
  %z = or <8 x i1> %y, %c1
  %w = select <8 x i1> %c2, <8 x i1> %z, <8 x i1> %x
  %s = select <8 x i1> %w, <8 x i32> %a, <8 x i32> %b
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @zext_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = load <8 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <8 x i32> %a, %b
  %c2 = icmp ult <8 x i32> %a, splat (i32 50)
  %y = and <8 x i1> %c1, %c2
  %z = zext <8 x i1> %y to <8 x i32>
  %s = sext <8 x i1> %c1 to <8 x i16>
  store <8 x i32> %z, ptr %out, align 1
  %o = getelementptr i8, ptr %out, i64 32
  store <8 x i16> %s, ptr %o, align 1
  ret void
}

define void @bits_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = load <8 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <8 x i32> %a, %b
  %c2 = icmp ult <8 x i32> %a, splat (i32 50)
  %y = or <8 x i1> %c1, %c2
  %bc = bitcast <8 x i1> %y to i8
  %bz = zext i8 %bc to i64
  store i64 %bz, ptr %out, align 1
  ret void
}

define void @reduce_or_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = load <8 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <8 x i32> %a, %b
  %c2 = icmp ult <8 x i32> %a, splat (i32 50)
  %y = and <8 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.or.v8i1(<8 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @reduce_and_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = load <8 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <8 x i32> %a, %b
  %c2 = icmp ult <8 x i32> %a, splat (i32 50)
  %y = or <8 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.and.v8i1(<8 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @reduce_xor_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = load <8 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <8 x i32> %a, %b
  %c2 = icmp ult <8 x i32> %a, splat (i32 50)
  %y = and <8 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.xor.v8i1(<8 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @extract_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %b = load <8 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <8 x i32> %a, %b
  %c2 = icmp ult <8 x i32> %a, splat (i32 50)
  %y = xor <8 x i1> %c1, %c2
  %l0 = extractelement <8 x i1> %y, i64 0
  %l1 = extractelement <8 x i1> %y, i64 7
  %l = xor i1 %l0, %l1
  %lz = zext i1 %l to i8
  store i8 %lz, ptr %out, align 1
  ret void
}

define void @trunc_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i32>, ptr %in, align 1
  %m = trunc <8 x i32> %a to <8 x i1>
  %b = load <8 x i32>, ptr %in2, align 1
  %s = select <8 x i1> %m, <8 x i32> %a, <8 x i32> %b
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @logic_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %b = load <16 x i8>, ptr %in2, align 1
  %c1 = icmp sgt <16 x i8> %a, %b
  %c2 = icmp ult <16 x i8> %a, splat (i8 50)
  %x = xor <16 x i1> %c1, splat (i1 true)
  %y = and <16 x i1> %x, %c2
  %z = or <16 x i1> %y, %c1
  %w = select <16 x i1> %c2, <16 x i1> %z, <16 x i1> %x
  %s = select <16 x i1> %w, <16 x i8> %a, <16 x i8> %b
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @zext_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %b = load <16 x i8>, ptr %in2, align 1
  %c1 = icmp sgt <16 x i8> %a, %b
  %c2 = icmp ult <16 x i8> %a, splat (i8 50)
  %y = and <16 x i1> %c1, %c2
  %z = zext <16 x i1> %y to <16 x i32>
  %s = sext <16 x i1> %c1 to <16 x i16>
  store <16 x i32> %z, ptr %out, align 1
  %o = getelementptr i8, ptr %out, i64 64
  store <16 x i16> %s, ptr %o, align 1
  ret void
}

define void @bits_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %b = load <16 x i8>, ptr %in2, align 1
  %c1 = icmp sgt <16 x i8> %a, %b
  %c2 = icmp ult <16 x i8> %a, splat (i8 50)
  %y = or <16 x i1> %c1, %c2
  %bc = bitcast <16 x i1> %y to i16
  %bz = zext i16 %bc to i64
  store i64 %bz, ptr %out, align 1
  ret void
}

define void @reduce_or_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %b = load <16 x i8>, ptr %in2, align 1
  %c1 = icmp sgt <16 x i8> %a, %b
  %c2 = icmp ult <16 x i8> %a, splat (i8 50)
  %y = and <16 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.or.v16i1(<16 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @reduce_and_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %b = load <16 x i8>, ptr %in2, align 1
  %c1 = icmp sgt <16 x i8> %a, %b
  %c2 = icmp ult <16 x i8> %a, splat (i8 50)
  %y = or <16 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.and.v16i1(<16 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @reduce_xor_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %b = load <16 x i8>, ptr %in2, align 1
  %c1 = icmp sgt <16 x i8> %a, %b
  %c2 = icmp ult <16 x i8> %a, splat (i8 50)
  %y = and <16 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.xor.v16i1(<16 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @extract_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %b = load <16 x i8>, ptr %in2, align 1
  %c1 = icmp sgt <16 x i8> %a, %b
  %c2 = icmp ult <16 x i8> %a, splat (i8 50)
  %y = xor <16 x i1> %c1, %c2
  %l0 = extractelement <16 x i1> %y, i64 0
  %l1 = extractelement <16 x i1> %y, i64 15
  %l = xor i1 %l0, %l1
  %lz = zext i1 %l to i8
  store i8 %lz, ptr %out, align 1
  ret void
}

define void @trunc_v16i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i8>, ptr %in, align 1
  %m = trunc <16 x i8> %a to <16 x i1>
  %b = load <16 x i8>, ptr %in2, align 1
  %s = select <16 x i1> %m, <16 x i8> %a, <16 x i8> %b
  store <16 x i8> %s, ptr %out, align 1
  ret void
}

define void @logic_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %b = load <32 x i8>, ptr %in2, align 1
  %c1 = icmp sgt <32 x i8> %a, %b
  %c2 = icmp ult <32 x i8> %a, splat (i8 50)
  %x = xor <32 x i1> %c1, splat (i1 true)
  %y = and <32 x i1> %x, %c2
  %z = or <32 x i1> %y, %c1
  %w = select <32 x i1> %c2, <32 x i1> %z, <32 x i1> %x
  %s = select <32 x i1> %w, <32 x i8> %a, <32 x i8> %b
  store <32 x i8> %s, ptr %out, align 1
  ret void
}

define void @zext_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %b = load <32 x i8>, ptr %in2, align 1
  %c1 = icmp sgt <32 x i8> %a, %b
  %c2 = icmp ult <32 x i8> %a, splat (i8 50)
  %y = and <32 x i1> %c1, %c2
  %z = zext <32 x i1> %y to <32 x i32>
  %s = sext <32 x i1> %c1 to <32 x i16>
  store <32 x i32> %z, ptr %out, align 1
  %o = getelementptr i8, ptr %out, i64 128
  store <32 x i16> %s, ptr %o, align 1
  ret void
}

define void @bits_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %b = load <32 x i8>, ptr %in2, align 1
  %c1 = icmp sgt <32 x i8> %a, %b
  %c2 = icmp ult <32 x i8> %a, splat (i8 50)
  %y = or <32 x i1> %c1, %c2
  %bc = bitcast <32 x i1> %y to i32
  %bz = zext i32 %bc to i64
  store i64 %bz, ptr %out, align 1
  ret void
}

define void @reduce_or_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %b = load <32 x i8>, ptr %in2, align 1
  %c1 = icmp sgt <32 x i8> %a, %b
  %c2 = icmp ult <32 x i8> %a, splat (i8 50)
  %y = and <32 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.or.v32i1(<32 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @reduce_and_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %b = load <32 x i8>, ptr %in2, align 1
  %c1 = icmp sgt <32 x i8> %a, %b
  %c2 = icmp ult <32 x i8> %a, splat (i8 50)
  %y = or <32 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.and.v32i1(<32 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @reduce_xor_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %b = load <32 x i8>, ptr %in2, align 1
  %c1 = icmp sgt <32 x i8> %a, %b
  %c2 = icmp ult <32 x i8> %a, splat (i8 50)
  %y = and <32 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.xor.v32i1(<32 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @extract_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %b = load <32 x i8>, ptr %in2, align 1
  %c1 = icmp sgt <32 x i8> %a, %b
  %c2 = icmp ult <32 x i8> %a, splat (i8 50)
  %y = xor <32 x i1> %c1, %c2
  %l0 = extractelement <32 x i1> %y, i64 0
  %l1 = extractelement <32 x i1> %y, i64 31
  %l = xor i1 %l0, %l1
  %lz = zext i1 %l to i8
  store i8 %lz, ptr %out, align 1
  ret void
}

define void @trunc_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %m = trunc <32 x i8> %a to <32 x i1>
  %b = load <32 x i8>, ptr %in2, align 1
  %s = select <32 x i1> %m, <32 x i8> %a, <32 x i8> %b
  store <32 x i8> %s, ptr %out, align 1
  ret void
}

define void @logic_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %b = load <8 x i16>, ptr %in2, align 1
  %c1 = icmp sgt <8 x i16> %a, %b
  %c2 = icmp ult <8 x i16> %a, splat (i16 50)
  %x = xor <8 x i1> %c1, splat (i1 true)
  %y = and <8 x i1> %x, %c2
  %z = or <8 x i1> %y, %c1
  %w = select <8 x i1> %c2, <8 x i1> %z, <8 x i1> %x
  %s = select <8 x i1> %w, <8 x i16> %a, <8 x i16> %b
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @zext_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %b = load <8 x i16>, ptr %in2, align 1
  %c1 = icmp sgt <8 x i16> %a, %b
  %c2 = icmp ult <8 x i16> %a, splat (i16 50)
  %y = and <8 x i1> %c1, %c2
  %z = zext <8 x i1> %y to <8 x i32>
  %s = sext <8 x i1> %c1 to <8 x i16>
  store <8 x i32> %z, ptr %out, align 1
  %o = getelementptr i8, ptr %out, i64 32
  store <8 x i16> %s, ptr %o, align 1
  ret void
}

define void @bits_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %b = load <8 x i16>, ptr %in2, align 1
  %c1 = icmp sgt <8 x i16> %a, %b
  %c2 = icmp ult <8 x i16> %a, splat (i16 50)
  %y = or <8 x i1> %c1, %c2
  %bc = bitcast <8 x i1> %y to i8
  %bz = zext i8 %bc to i64
  store i64 %bz, ptr %out, align 1
  ret void
}

define void @reduce_or_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %b = load <8 x i16>, ptr %in2, align 1
  %c1 = icmp sgt <8 x i16> %a, %b
  %c2 = icmp ult <8 x i16> %a, splat (i16 50)
  %y = and <8 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.or.v8i1(<8 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @reduce_and_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %b = load <8 x i16>, ptr %in2, align 1
  %c1 = icmp sgt <8 x i16> %a, %b
  %c2 = icmp ult <8 x i16> %a, splat (i16 50)
  %y = or <8 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.and.v8i1(<8 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @reduce_xor_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %b = load <8 x i16>, ptr %in2, align 1
  %c1 = icmp sgt <8 x i16> %a, %b
  %c2 = icmp ult <8 x i16> %a, splat (i16 50)
  %y = and <8 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.xor.v8i1(<8 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @extract_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %b = load <8 x i16>, ptr %in2, align 1
  %c1 = icmp sgt <8 x i16> %a, %b
  %c2 = icmp ult <8 x i16> %a, splat (i16 50)
  %y = xor <8 x i1> %c1, %c2
  %l0 = extractelement <8 x i1> %y, i64 0
  %l1 = extractelement <8 x i1> %y, i64 7
  %l = xor i1 %l0, %l1
  %lz = zext i1 %l to i8
  store i8 %lz, ptr %out, align 1
  ret void
}

define void @trunc_v8i16(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <8 x i16>, ptr %in, align 1
  %m = trunc <8 x i16> %a to <8 x i1>
  %b = load <8 x i16>, ptr %in2, align 1
  %s = select <8 x i1> %m, <8 x i16> %a, <8 x i16> %b
  store <8 x i16> %s, ptr %out, align 1
  ret void
}

define void @logic_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %b = load <4 x i64>, ptr %in2, align 1
  %c1 = icmp sgt <4 x i64> %a, %b
  %c2 = icmp ult <4 x i64> %a, splat (i64 50)
  %x = xor <4 x i1> %c1, splat (i1 true)
  %y = and <4 x i1> %x, %c2
  %z = or <4 x i1> %y, %c1
  %w = select <4 x i1> %c2, <4 x i1> %z, <4 x i1> %x
  %s = select <4 x i1> %w, <4 x i64> %a, <4 x i64> %b
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define void @zext_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %b = load <4 x i64>, ptr %in2, align 1
  %c1 = icmp sgt <4 x i64> %a, %b
  %c2 = icmp ult <4 x i64> %a, splat (i64 50)
  %y = and <4 x i1> %c1, %c2
  %z = zext <4 x i1> %y to <4 x i32>
  %s = sext <4 x i1> %c1 to <4 x i16>
  store <4 x i32> %z, ptr %out, align 1
  %o = getelementptr i8, ptr %out, i64 16
  store <4 x i16> %s, ptr %o, align 1
  ret void
}

define void @bits_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %b = load <4 x i64>, ptr %in2, align 1
  %c1 = icmp sgt <4 x i64> %a, %b
  %c2 = icmp ult <4 x i64> %a, splat (i64 50)
  %y = or <4 x i1> %c1, %c2
  %bc = bitcast <4 x i1> %y to i4
  %bz = zext i4 %bc to i64
  store i64 %bz, ptr %out, align 1
  ret void
}

define void @reduce_or_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %b = load <4 x i64>, ptr %in2, align 1
  %c1 = icmp sgt <4 x i64> %a, %b
  %c2 = icmp ult <4 x i64> %a, splat (i64 50)
  %y = and <4 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.or.v4i1(<4 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @reduce_and_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %b = load <4 x i64>, ptr %in2, align 1
  %c1 = icmp sgt <4 x i64> %a, %b
  %c2 = icmp ult <4 x i64> %a, splat (i64 50)
  %y = or <4 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.and.v4i1(<4 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @reduce_xor_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %b = load <4 x i64>, ptr %in2, align 1
  %c1 = icmp sgt <4 x i64> %a, %b
  %c2 = icmp ult <4 x i64> %a, splat (i64 50)
  %y = and <4 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.xor.v4i1(<4 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @extract_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %b = load <4 x i64>, ptr %in2, align 1
  %c1 = icmp sgt <4 x i64> %a, %b
  %c2 = icmp ult <4 x i64> %a, splat (i64 50)
  %y = xor <4 x i1> %c1, %c2
  %l0 = extractelement <4 x i1> %y, i64 0
  %l1 = extractelement <4 x i1> %y, i64 3
  %l = xor i1 %l0, %l1
  %lz = zext i1 %l to i8
  store i8 %lz, ptr %out, align 1
  ret void
}

define void @trunc_v4i64(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <4 x i64>, ptr %in, align 1
  %m = trunc <4 x i64> %a to <4 x i1>
  %b = load <4 x i64>, ptr %in2, align 1
  %s = select <4 x i1> %m, <4 x i64> %a, <4 x i64> %b
  store <4 x i64> %s, ptr %out, align 1
  ret void
}

define void @logic_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %b = load <16 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <16 x i32> %a, %b
  %c2 = icmp ult <16 x i32> %a, splat (i32 50)
  %x = xor <16 x i1> %c1, splat (i1 true)
  %y = and <16 x i1> %x, %c2
  %z = or <16 x i1> %y, %c1
  %w = select <16 x i1> %c2, <16 x i1> %z, <16 x i1> %x
  %s = select <16 x i1> %w, <16 x i32> %a, <16 x i32> %b
  store <16 x i32> %s, ptr %out, align 1
  ret void
}

define void @zext_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %b = load <16 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <16 x i32> %a, %b
  %c2 = icmp ult <16 x i32> %a, splat (i32 50)
  %y = and <16 x i1> %c1, %c2
  %z = zext <16 x i1> %y to <16 x i32>
  %s = sext <16 x i1> %c1 to <16 x i16>
  store <16 x i32> %z, ptr %out, align 1
  %o = getelementptr i8, ptr %out, i64 64
  store <16 x i16> %s, ptr %o, align 1
  ret void
}

define void @bits_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %b = load <16 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <16 x i32> %a, %b
  %c2 = icmp ult <16 x i32> %a, splat (i32 50)
  %y = or <16 x i1> %c1, %c2
  %bc = bitcast <16 x i1> %y to i16
  %bz = zext i16 %bc to i64
  store i64 %bz, ptr %out, align 1
  ret void
}

define void @reduce_or_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %b = load <16 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <16 x i32> %a, %b
  %c2 = icmp ult <16 x i32> %a, splat (i32 50)
  %y = and <16 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.or.v16i1(<16 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @reduce_and_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %b = load <16 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <16 x i32> %a, %b
  %c2 = icmp ult <16 x i32> %a, splat (i32 50)
  %y = or <16 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.and.v16i1(<16 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @reduce_xor_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %b = load <16 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <16 x i32> %a, %b
  %c2 = icmp ult <16 x i32> %a, splat (i32 50)
  %y = and <16 x i1> %c1, %c2
  %r = call i1 @llvm.vector.reduce.xor.v16i1(<16 x i1> %y)
  %rz = zext i1 %r to i8
  store i8 %rz, ptr %out, align 1
  ret void
}

define void @extract_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %b = load <16 x i32>, ptr %in2, align 1
  %c1 = icmp sgt <16 x i32> %a, %b
  %c2 = icmp ult <16 x i32> %a, splat (i32 50)
  %y = xor <16 x i1> %c1, %c2
  %l0 = extractelement <16 x i1> %y, i64 0
  %l1 = extractelement <16 x i1> %y, i64 15
  %l = xor i1 %l0, %l1
  %lz = zext i1 %l to i8
  store i8 %lz, ptr %out, align 1
  ret void
}

define void @trunc_v16i32(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %m = trunc <16 x i32> %a to <16 x i1>
  %b = load <16 x i32>, ptr %in2, align 1
  %s = select <16 x i1> %m, <16 x i32> %a, <16 x i32> %b
  store <16 x i32> %s, ptr %out, align 1
  ret void
}

define void @loop_mask_v8i32(ptr %in, ptr %in2, ptr %out) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %acc = phi <8 x i1> [ zeroinitializer, %entry ], [ %acc.next, %loop ]
  %g = getelementptr i32, ptr %in, i64 %i
  %v = load <8 x i32>, ptr %g, align 1
  %c = icmp ugt <8 x i32> %v, splat (i32 3000000000)
  %acc.next = or <8 x i1> %acc, %c
  %i.next = add i64 %i, 8
  %more = icmp ult i64 %i.next, 32
  br i1 %more, label %loop, label %done
done:
  %s = select <8 x i1> %acc.next, <8 x i32> splat (i32 1), <8 x i32> splat (i32 2)
  store <8 x i32> %s, ptr %out, align 1
  ret void
}

define void @hex_v32i8(ptr %in, ptr %in2, ptr %out) #0 {
  %a = load <32 x i8>, ptr %in, align 1
  %w = sext <32 x i8> %a to <32 x i32>
  %d = add nsw <32 x i32> %w, splat (i32 -48)
  %c = icmp ult <32 x i32> %d, splat (i32 10)
  %l = add nsw <32 x i32> %w, splat (i32 -97)
  %cl = icmp ult <32 x i32> %l, splat (i32 6)
  %h = select <32 x i1> %c, <32 x i1> splat (i1 true), <32 x i1> %cl
  %x = add nsw <32 x i32> %w, splat (i32 -87)
  %u = add nsw <32 x i32> %w, splat (i32 -55)
  %s1 = select <32 x i1> %cl, <32 x i32> %x, <32 x i32> %u
  %s2 = select <32 x i1> %c, <32 x i32> %d, <32 x i32> %s1
  %s3 = select <32 x i1> %h, <32 x i32> %s2, <32 x i32> zeroinitializer
  %t = trunc <32 x i32> %s3 to <32 x i8>
  store <32 x i8> %t, ptr %out, align 1
  ret void
}

declare i1 @llvm.vector.reduce.and.v16i1(<16 x i1>)
declare i1 @llvm.vector.reduce.and.v32i1(<32 x i1>)
declare i1 @llvm.vector.reduce.and.v4i1(<4 x i1>)
declare i1 @llvm.vector.reduce.and.v8i1(<8 x i1>)
declare i1 @llvm.vector.reduce.or.v16i1(<16 x i1>)
declare i1 @llvm.vector.reduce.or.v32i1(<32 x i1>)
declare i1 @llvm.vector.reduce.or.v4i1(<4 x i1>)
declare i1 @llvm.vector.reduce.or.v8i1(<8 x i1>)
declare i1 @llvm.vector.reduce.xor.v16i1(<16 x i1>)
declare i1 @llvm.vector.reduce.xor.v32i1(<32 x i1>)
declare i1 @llvm.vector.reduce.xor.v4i1(<4 x i1>)
declare i1 @llvm.vector.reduce.xor.v8i1(<8 x i1>)
attributes #0 = { "target-cpu"="nehalem" }
