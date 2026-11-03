; Reassemble integer fields into a vector, then use the complete vector.
; Negative cases keep holes, reordered bits and independently sourced fields.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define void @bytes64(i64 %x, i64 %other, ptr %out) {
entry:
  %e0 = trunc i64 %x to i8
  %s1 = lshr i64 %x, 8
  %e1 = trunc i64 %s1 to i8
  %s2 = lshr i64 %x, 16
  %e2 = trunc i64 %s2 to i8
  %s3 = lshr i64 %x, 24
  %e3 = trunc i64 %s3 to i8
  %s4 = lshr i64 %x, 32
  %e4 = trunc i64 %s4 to i8
  %s5 = lshr i64 %x, 40
  %e5 = trunc i64 %s5 to i8
  %s6 = lshr i64 %x, 48
  %e6 = trunc i64 %s6 to i8
  %s7 = lshr i64 %x, 56
  %e7 = trunc i64 %s7 to i8
  %v0 = insertelement <8 x i8> poison, i8 %e0, i64 0
  %v1 = insertelement <8 x i8> %v0, i8 %e1, i64 1
  %v2 = insertelement <8 x i8> %v1, i8 %e2, i64 2
  %v3 = insertelement <8 x i8> %v2, i8 %e3, i64 3
  %v4 = insertelement <8 x i8> %v3, i8 %e4, i64 4
  %v5 = insertelement <8 x i8> %v4, i8 %e5, i64 5
  %v6 = insertelement <8 x i8> %v5, i8 %e6, i64 6
  %v7 = insertelement <8 x i8> %v6, i8 %e7, i64 7
  store <8 x i8> %v7, ptr %out, align 1
  ret void
}

define void @bytes32(i64 %x, i64 %other, ptr %out) {
entry:
  %small = trunc i64 %x to i32
  %e0 = trunc i32 %small to i8
  %s1 = lshr i32 %small, 8
  %e1 = trunc i32 %s1 to i8
  %s2 = lshr i32 %small, 16
  %e2 = trunc i32 %s2 to i8
  %s3 = lshr i32 %small, 24
  %e3 = trunc i32 %s3 to i8
  %v0 = insertelement <4 x i8> poison, i8 %e0, i64 0
  %v1 = insertelement <4 x i8> %v0, i8 %e1, i64 1
  %v2 = insertelement <4 x i8> %v1, i8 %e2, i64 2
  %v3 = insertelement <4 x i8> %v2, i8 %e3, i64 3
  store <4 x i8> %v3, ptr %out, align 1
  ret void
}

define void @words64(i64 %x, i64 %other, ptr %out) {
entry:
  %e0 = trunc i64 %x to i16
  %s1 = lshr i64 %x, 16
  %e1 = trunc i64 %s1 to i16
  %s2 = lshr i64 %x, 32
  %e2 = trunc i64 %s2 to i16
  %s3 = lshr i64 %x, 48
  %e3 = trunc i64 %s3 to i16
  %v0 = insertelement <4 x i16> poison, i16 %e0, i64 0
  %v1 = insertelement <4 x i16> %v0, i16 %e1, i64 1
  %v2 = insertelement <4 x i16> %v1, i16 %e2, i64 2
  %v3 = insertelement <4 x i16> %v2, i16 %e3, i64 3
  store <4 x i16> %v3, ptr %out, align 1
  ret void
}

define void @words32(i64 %x, i64 %other, ptr %out) {
entry:
  %small = trunc i64 %x to i32
  %e0 = trunc i32 %small to i16
  %s1 = lshr i32 %small, 16
  %e1 = trunc i32 %s1 to i16
  %v0 = insertelement <2 x i16> poison, i16 %e0, i64 0
  %v1 = insertelement <2 x i16> %v0, i16 %e1, i64 1
  store <2 x i16> %v1, ptr %out, align 1
  ret void
}

define void @dwords64(i64 %x, i64 %other, ptr %out) {
entry:
  %e0 = trunc i64 %x to i32
  %s1 = lshr i64 %x, 32
  %e1 = trunc i64 %s1 to i32
  %v0 = insertelement <2 x i32> poison, i32 %e0, i64 0
  %v1 = insertelement <2 x i32> %v0, i32 %e1, i64 1
  store <2 x i32> %v1, ptr %out, align 1
  ret void
}

define void @signed_bytes64(i64 %x, i64 %other, ptr %out) {
entry:
  %e0 = trunc i64 %x to i8
  %s1 = ashr i64 %x, 8
  %e1 = trunc i64 %s1 to i8
  %s2 = ashr i64 %x, 16
  %e2 = trunc i64 %s2 to i8
  %s3 = ashr i64 %x, 24
  %e3 = trunc i64 %s3 to i8
  %s4 = ashr i64 %x, 32
  %e4 = trunc i64 %s4 to i8
  %s5 = ashr i64 %x, 40
  %e5 = trunc i64 %s5 to i8
  %s6 = ashr i64 %x, 48
  %e6 = trunc i64 %s6 to i8
  %s7 = ashr i64 %x, 56
  %e7 = trunc i64 %s7 to i8
  %v0 = insertelement <8 x i8> poison, i8 %e0, i64 0
  %v1 = insertelement <8 x i8> %v0, i8 %e1, i64 1
  %v2 = insertelement <8 x i8> %v1, i8 %e2, i64 2
  %v3 = insertelement <8 x i8> %v2, i8 %e3, i64 3
  %v4 = insertelement <8 x i8> %v3, i8 %e4, i64 4
  %v5 = insertelement <8 x i8> %v4, i8 %e5, i64 5
  %v6 = insertelement <8 x i8> %v5, i8 %e6, i64 6
  %v7 = insertelement <8 x i8> %v6, i8 %e7, i64 7
  store <8 x i8> %v7, ptr %out, align 1
  ret void
}

define void @scrambled64(i64 %x, i64 %other, ptr %out) {
entry:
  %e0 = trunc i64 %x to i8
  %s1 = lshr i64 %x, 8
  %e1 = trunc i64 %s1 to i8
  %s2 = lshr i64 %x, 16
  %e2 = trunc i64 %s2 to i8
  %s3 = lshr i64 %x, 24
  %e3 = trunc i64 %s3 to i8
  %s4 = lshr i64 %x, 32
  %e4 = trunc i64 %s4 to i8
  %s5 = lshr i64 %x, 40
  %e5 = trunc i64 %s5 to i8
  %s6 = lshr i64 %x, 48
  %e6 = trunc i64 %s6 to i8
  %s7 = lshr i64 %x, 56
  %e7 = trunc i64 %s7 to i8
  %v0 = insertelement <8 x i8> poison, i8 %e7, i64 7
  %v1 = insertelement <8 x i8> %v0, i8 %e2, i64 2
  %v2 = insertelement <8 x i8> %v1, i8 %e0, i64 0
  %v3 = insertelement <8 x i8> %v2, i8 %e5, i64 5
  %v4 = insertelement <8 x i8> %v3, i8 %e3, i64 3
  %v5 = insertelement <8 x i8> %v4, i8 %e6, i64 6
  %v6 = insertelement <8 x i8> %v5, i8 %e1, i64 1
  %v7 = insertelement <8 x i8> %v6, i8 %e4, i64 4
  store <8 x i8> %v7, ptr %out, align 1
  ret void
}

define void @reverse64(i64 %x, i64 %other, ptr %out) {
entry:
  %s0 = lshr i64 %x, 56
  %e0 = trunc i64 %s0 to i8
  %s1 = lshr i64 %x, 48
  %e1 = trunc i64 %s1 to i8
  %s2 = lshr i64 %x, 40
  %e2 = trunc i64 %s2 to i8
  %s3 = lshr i64 %x, 32
  %e3 = trunc i64 %s3 to i8
  %s4 = lshr i64 %x, 24
  %e4 = trunc i64 %s4 to i8
  %s5 = lshr i64 %x, 16
  %e5 = trunc i64 %s5 to i8
  %s6 = lshr i64 %x, 8
  %e6 = trunc i64 %s6 to i8
  %e7 = trunc i64 %x to i8
  %v0 = insertelement <8 x i8> poison, i8 %e0, i64 0
  %v1 = insertelement <8 x i8> %v0, i8 %e1, i64 1
  %v2 = insertelement <8 x i8> %v1, i8 %e2, i64 2
  %v3 = insertelement <8 x i8> %v2, i8 %e3, i64 3
  %v4 = insertelement <8 x i8> %v3, i8 %e4, i64 4
  %v5 = insertelement <8 x i8> %v4, i8 %e5, i64 5
  %v6 = insertelement <8 x i8> %v5, i8 %e6, i64 6
  %v7 = insertelement <8 x i8> %v6, i8 %e7, i64 7
  store <8 x i8> %v7, ptr %out, align 1
  ret void
}

define void @shifted64(i64 %x, i64 %other, ptr %out) {
entry:
  %e0 = trunc i64 %x to i8
  %s1 = lshr i64 %x, 8
  %e1 = trunc i64 %s1 to i8
  %s2 = lshr i64 %x, 16
  %e2 = trunc i64 %s2 to i8
  %s3 = lshr i64 %x, 25
  %e3 = trunc i64 %s3 to i8
  %s4 = lshr i64 %x, 32
  %e4 = trunc i64 %s4 to i8
  %s5 = lshr i64 %x, 40
  %e5 = trunc i64 %s5 to i8
  %s6 = lshr i64 %x, 48
  %e6 = trunc i64 %s6 to i8
  %s7 = lshr i64 %x, 56
  %e7 = trunc i64 %s7 to i8
  %v0 = insertelement <8 x i8> poison, i8 %e0, i64 0
  %v1 = insertelement <8 x i8> %v0, i8 %e1, i64 1
  %v2 = insertelement <8 x i8> %v1, i8 %e2, i64 2
  %v3 = insertelement <8 x i8> %v2, i8 %e3, i64 3
  %v4 = insertelement <8 x i8> %v3, i8 %e4, i64 4
  %v5 = insertelement <8 x i8> %v4, i8 %e5, i64 5
  %v6 = insertelement <8 x i8> %v5, i8 %e6, i64 6
  %v7 = insertelement <8 x i8> %v6, i8 %e7, i64 7
  store <8 x i8> %v7, ptr %out, align 1
  ret void
}

define void @mixed64(i64 %x, i64 %other, ptr %out) {
entry:
  %e0 = trunc i64 %x to i8
  %s1 = lshr i64 %x, 8
  %e1 = trunc i64 %s1 to i8
  %s2 = lshr i64 %x, 16
  %e2 = trunc i64 %s2 to i8
  %s3 = lshr i64 %x, 24
  %e3 = trunc i64 %s3 to i8
  %s4 = lshr i64 %x, 32
  %e4 = trunc i64 %s4 to i8
  %s5 = lshr i64 %x, 40
  %e5 = trunc i64 %s5 to i8
  %s6 = lshr i64 %x, 48
  %e6 = trunc i64 %s6 to i8
  %s7 = lshr i64 %other, 56
  %e7 = trunc i64 %s7 to i8
  %v0 = insertelement <8 x i8> poison, i8 %e0, i64 0
  %v1 = insertelement <8 x i8> %v0, i8 %e1, i64 1
  %v2 = insertelement <8 x i8> %v1, i8 %e2, i64 2
  %v3 = insertelement <8 x i8> %v2, i8 %e3, i64 3
  %v4 = insertelement <8 x i8> %v3, i8 %e4, i64 4
  %v5 = insertelement <8 x i8> %v4, i8 %e5, i64 5
  %v6 = insertelement <8 x i8> %v5, i8 %e6, i64 6
  %v7 = insertelement <8 x i8> %v6, i8 %e7, i64 7
  store <8 x i8> %v7, ptr %out, align 1
  ret void
}

define void @partial64(i64 %x, i64 %other, ptr %out) {
entry:
  %e0 = trunc i64 %x to i8
  %s1 = lshr i64 %x, 8
  %e1 = trunc i64 %s1 to i8
  %s2 = lshr i64 %x, 16
  %e2 = trunc i64 %s2 to i8
  %s3 = lshr i64 %x, 24
  %e3 = trunc i64 %s3 to i8
  %s4 = lshr i64 %x, 32
  %e4 = trunc i64 %s4 to i8
  %s5 = lshr i64 %x, 40
  %e5 = trunc i64 %s5 to i8
  %s6 = lshr i64 %x, 48
  %e6 = trunc i64 %s6 to i8
  %v0 = insertelement <8 x i8> zeroinitializer, i8 %e0, i64 0
  %v1 = insertelement <8 x i8> %v0, i8 %e1, i64 1
  %v2 = insertelement <8 x i8> %v1, i8 %e2, i64 2
  %v3 = insertelement <8 x i8> %v2, i8 %e3, i64 3
  %v4 = insertelement <8 x i8> %v3, i8 %e4, i64 4
  %v5 = insertelement <8 x i8> %v4, i8 %e5, i64 5
  %v6 = insertelement <8 x i8> %v5, i8 %e6, i64 6
  store <8 x i8> %v6, ptr %out, align 1
  ret void
}

define void @duplicate64(i64 %x, i64 %other, ptr %out) {
entry:
  %e0 = trunc i64 %x to i8
  %s1 = lshr i64 %x, 8
  %e1 = trunc i64 %s1 to i8
  %s2 = lshr i64 %x, 16
  %e2 = trunc i64 %s2 to i8
  %s3 = lshr i64 %x, 24
  %e3 = trunc i64 %s3 to i8
  %s4 = lshr i64 %x, 32
  %e4 = trunc i64 %s4 to i8
  %s5 = lshr i64 %x, 40
  %e5 = trunc i64 %s5 to i8
  %s6 = lshr i64 %x, 48
  %e6 = trunc i64 %s6 to i8
  %s7 = lshr i64 %x, 56
  %e7 = trunc i64 %s7 to i8
  %v0 = insertelement <8 x i8> zeroinitializer, i8 %e0, i64 0
  %v1 = insertelement <8 x i8> %v0, i8 %e1, i64 1
  %v2 = insertelement <8 x i8> %v1, i8 %e2, i64 2
  %v3 = insertelement <8 x i8> %v2, i8 %e3, i64 3
  %v4 = insertelement <8 x i8> %v3, i8 %e4, i64 4
  %v5 = insertelement <8 x i8> %v4, i8 %e5, i64 5
  %v6 = insertelement <8 x i8> %v5, i8 %e6, i64 6
  %v7 = insertelement <8 x i8> %v6, i8 %e6, i64 6
  store <8 x i8> %v7, ptr %out, align 1
  ret void
}

define void @shared64(i64 %x, i64 %other, ptr %out) {
entry:
  %e0 = trunc i64 %x to i8
  %s1 = lshr i64 %x, 8
  %e1 = trunc i64 %s1 to i8
  %s2 = lshr i64 %x, 16
  %e2 = trunc i64 %s2 to i8
  %s3 = lshr i64 %x, 24
  %e3 = trunc i64 %s3 to i8
  %s4 = lshr i64 %x, 32
  %e4 = trunc i64 %s4 to i8
  %s5 = lshr i64 %x, 40
  %e5 = trunc i64 %s5 to i8
  %s6 = lshr i64 %x, 48
  %e6 = trunc i64 %s6 to i8
  %s7 = lshr i64 %x, 56
  %e7 = trunc i64 %s7 to i8
  %v0 = insertelement <8 x i8> zeroinitializer, i8 %e0, i64 0
  %shared = getelementptr i8, ptr %out, i64 8
  store <8 x i8> %v0, ptr %shared, align 1
  %v1 = insertelement <8 x i8> %v0, i8 %e1, i64 1
  %v2 = insertelement <8 x i8> %v1, i8 %e2, i64 2
  %v3 = insertelement <8 x i8> %v2, i8 %e3, i64 3
  %v4 = insertelement <8 x i8> %v3, i8 %e4, i64 4
  %v5 = insertelement <8 x i8> %v4, i8 %e5, i64 5
  %v6 = insertelement <8 x i8> %v5, i8 %e6, i64 6
  %v7 = insertelement <8 x i8> %v6, i8 %e7, i64 7
  store <8 x i8> %v7, ptr %out, align 1
  ret void
}

define void @encoded(i64 %x, i64 %other, ptr %out) {
entry:
  %int = trunc i64 %x to i32
  %float = sitofp i32 %int to double
  %bits = bitcast double %float to i64
  %e0 = trunc i64 %bits to i8
  %s1 = lshr i64 %bits, 8
  %e1 = trunc i64 %s1 to i8
  %s2 = lshr i64 %bits, 16
  %e2 = trunc i64 %s2 to i8
  %s3 = lshr i64 %bits, 24
  %e3 = trunc i64 %s3 to i8
  %s4 = lshr i64 %bits, 32
  %e4 = trunc i64 %s4 to i8
  %s5 = lshr i64 %bits, 40
  %e5 = trunc i64 %s5 to i8
  %s6 = lshr i64 %bits, 48
  %e6 = trunc i64 %s6 to i8
  %s7 = lshr i64 %bits, 56
  %e7 = trunc i64 %s7 to i8
  %v0 = insertelement <8 x i8> poison, i8 %e0, i64 0
  %v1 = insertelement <8 x i8> %v0, i8 %e1, i64 1
  %v2 = insertelement <8 x i8> %v1, i8 %e2, i64 2
  %v3 = insertelement <8 x i8> %v2, i8 %e3, i64 3
  %v4 = insertelement <8 x i8> %v3, i8 %e4, i64 4
  %v5 = insertelement <8 x i8> %v4, i8 %e5, i64 5
  %v6 = insertelement <8 x i8> %v5, i8 %e6, i64 6
  %v7 = insertelement <8 x i8> %v6, i8 %e7, i64 7
  %masked = and <8 x i8> %v7, <i8 15, i8 15, i8 15, i8 15, i8 15, i8 15, i8 15, i8 15>
  %ascii = or <8 x i8> %masked, <i8 48, i8 48, i8 48, i8 48, i8 48, i8 48, i8 48, i8 48>
  %dup = shufflevector <8 x i8> %ascii, <8 x i8> poison, <16 x i32> <i32 0, i32 0, i32 1, i32 1, i32 2, i32 2, i32 3, i32 3, i32 4, i32 4, i32 5, i32 5, i32 6, i32 6, i32 7, i32 7>
  store <16 x i8> %dup, ptr %out, align 1
  ret void
}


define void @floating32(float %input, ptr %out) {
entry:
  %x = bitcast float %input to i32
  %e0 = trunc i32 %x to i8
  %s1 = lshr i32 %x, 8
  %e1 = trunc i32 %s1 to i8
  %s2 = lshr i32 %x, 16
  %e2 = trunc i32 %s2 to i8
  %s3 = lshr i32 %x, 24
  %e3 = trunc i32 %s3 to i8
  %v0 = insertelement <4 x i8> poison, i8 %e0, i64 0
  %v1 = insertelement <4 x i8> %v0, i8 %e1, i64 1
  %v2 = insertelement <4 x i8> %v1, i8 %e2, i64 2
  %v3 = insertelement <4 x i8> %v2, i8 %e3, i64 3
  store <4 x i8> %v3, ptr %out, align 1
  ret void
}

define void @floating64(double %input, ptr %out) {
entry:
  %x = bitcast double %input to i64
  %e0 = trunc i64 %x to i8
  %s1 = lshr i64 %x, 8
  %e1 = trunc i64 %s1 to i8
  %s2 = lshr i64 %x, 16
  %e2 = trunc i64 %s2 to i8
  %s3 = lshr i64 %x, 24
  %e3 = trunc i64 %s3 to i8
  %s4 = lshr i64 %x, 32
  %e4 = trunc i64 %s4 to i8
  %s5 = lshr i64 %x, 40
  %e5 = trunc i64 %s5 to i8
  %s6 = lshr i64 %x, 48
  %e6 = trunc i64 %s6 to i8
  %s7 = lshr i64 %x, 56
  %e7 = trunc i64 %s7 to i8
  %v0 = insertelement <8 x i8> poison, i8 %e0, i64 0
  %v1 = insertelement <8 x i8> %v0, i8 %e1, i64 1
  %v2 = insertelement <8 x i8> %v1, i8 %e2, i64 2
  %v3 = insertelement <8 x i8> %v2, i8 %e3, i64 3
  %v4 = insertelement <8 x i8> %v3, i8 %e4, i64 4
  %v5 = insertelement <8 x i8> %v4, i8 %e5, i64 5
  %v6 = insertelement <8 x i8> %v5, i8 %e6, i64 6
  %v7 = insertelement <8 x i8> %v6, i8 %e7, i64 7
  store <8 x i8> %v7, ptr %out, align 1
  ret void
}
