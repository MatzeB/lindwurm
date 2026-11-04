; Handwritten aggregate-copy shapes. Sources are private byval snapshots;
; separate arguments may originate from overlapping input ranges.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

%B16 = type { [16 x i8] }
%B32 = type { [32 x i8] }
%B48 = type { [48 x i8] }
%B64 = type { [64 x i8] }
%B31 = type { [31 x i8] }
%B63 = type { [63 x i8] }

declare i64 @read_16(ptr byval(%B16) align 8)
declare i64 @read_32(ptr byval(%B32) align 8)
declare i64 @read_48(ptr byval(%B48) align 8)
declare i64 @read_64(ptr byval(%B64) align 8)
declare i64 @read_31(ptr byval(%B31) align 8)
declare i64 @read_63(ptr byval(%B63) align 8)
declare i64 @read_pair(ptr byval(%B32) align 4, ptr byval(%B32) align 4)
declare float @read_float(ptr byval(%B32) align 8)
declare i64 @read_vector(<4 x i64>, ptr byval(%B32) align 8)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @llvm.memmove.p0.p0.i64(ptr, ptr, i64, i1)
define i64 @copy_byval_avx2_16_a4(ptr %p) #0 {
  %r = call i64 @read_16(ptr byval(%B16) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_avx2_16_a8(ptr %p) #0 {
  %r = call i64 @read_16(ptr byval(%B16) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_avx2_16_a16(ptr %p) #0 {
  %r = call i64 @read_16(ptr byval(%B16) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_avx2_32_a4(ptr %p) #0 {
  %r = call i64 @read_32(ptr byval(%B32) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_avx2_32_a8(ptr %p) #0 {
  %r = call i64 @read_32(ptr byval(%B32) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_avx2_32_a16(ptr %p) #0 {
  %r = call i64 @read_32(ptr byval(%B32) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_avx2_48_a4(ptr %p) #0 {
  %r = call i64 @read_48(ptr byval(%B48) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_avx2_48_a8(ptr %p) #0 {
  %r = call i64 @read_48(ptr byval(%B48) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_avx2_48_a16(ptr %p) #0 {
  %r = call i64 @read_48(ptr byval(%B48) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_avx2_64_a4(ptr %p) #0 {
  %r = call i64 @read_64(ptr byval(%B64) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_avx2_64_a8(ptr %p) #0 {
  %r = call i64 @read_64(ptr byval(%B64) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_avx2_64_a16(ptr %p) #0 {
  %r = call i64 @read_64(ptr byval(%B64) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_sse2_16_a4(ptr %p) #1 {
  %r = call i64 @read_16(ptr byval(%B16) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_sse2_16_a8(ptr %p) #1 {
  %r = call i64 @read_16(ptr byval(%B16) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_sse2_16_a16(ptr %p) #1 {
  %r = call i64 @read_16(ptr byval(%B16) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_sse2_32_a4(ptr %p) #1 {
  %r = call i64 @read_32(ptr byval(%B32) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_sse2_32_a8(ptr %p) #1 {
  %r = call i64 @read_32(ptr byval(%B32) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_sse2_32_a16(ptr %p) #1 {
  %r = call i64 @read_32(ptr byval(%B32) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_sse2_48_a4(ptr %p) #1 {
  %r = call i64 @read_48(ptr byval(%B48) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_sse2_48_a8(ptr %p) #1 {
  %r = call i64 @read_48(ptr byval(%B48) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_sse2_48_a16(ptr %p) #1 {
  %r = call i64 @read_48(ptr byval(%B48) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_sse2_64_a4(ptr %p) #1 {
  %r = call i64 @read_64(ptr byval(%B64) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_sse2_64_a8(ptr %p) #1 {
  %r = call i64 @read_64(ptr byval(%B64) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_sse2_64_a16(ptr %p) #1 {
  %r = call i64 @read_64(ptr byval(%B64) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_avx1_16_a4(ptr %p) #2 {
  %r = call i64 @read_16(ptr byval(%B16) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_avx1_16_a8(ptr %p) #2 {
  %r = call i64 @read_16(ptr byval(%B16) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_avx1_16_a16(ptr %p) #2 {
  %r = call i64 @read_16(ptr byval(%B16) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_avx1_32_a4(ptr %p) #2 {
  %r = call i64 @read_32(ptr byval(%B32) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_avx1_32_a8(ptr %p) #2 {
  %r = call i64 @read_32(ptr byval(%B32) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_avx1_32_a16(ptr %p) #2 {
  %r = call i64 @read_32(ptr byval(%B32) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_avx1_48_a4(ptr %p) #2 {
  %r = call i64 @read_48(ptr byval(%B48) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_avx1_48_a8(ptr %p) #2 {
  %r = call i64 @read_48(ptr byval(%B48) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_avx1_48_a16(ptr %p) #2 {
  %r = call i64 @read_48(ptr byval(%B48) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_avx1_64_a4(ptr %p) #2 {
  %r = call i64 @read_64(ptr byval(%B64) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_avx1_64_a8(ptr %p) #2 {
  %r = call i64 @read_64(ptr byval(%B64) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_avx1_64_a16(ptr %p) #2 {
  %r = call i64 @read_64(ptr byval(%B64) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_tail_31(ptr %p) #0 {
  %r = call i64 @read_31(ptr byval(%B31) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_tail_63(ptr %p) #0 {
  %r = call i64 @read_63(ptr byval(%B63) align 4 %p)
  ret i64 %r
}
define i64 @forward_byval_16(ptr byval(%B16) align 8 %p) #0 {
  %r = call i64 @read_16(ptr byval(%B16) align 8 %p)
  ret i64 %r
}
define i64 @forward_byval_32(ptr byval(%B32) align 8 %p) #0 {
  %r = call i64 @read_32(ptr byval(%B32) align 8 %p)
  ret i64 %r
}
define i64 @forward_byval_48(ptr byval(%B48) align 8 %p) #0 {
  %r = call i64 @read_48(ptr byval(%B48) align 8 %p)
  ret i64 %r
}
define i64 @forward_byval_64(ptr byval(%B64) align 8 %p) #0 {
  %r = call i64 @read_64(ptr byval(%B64) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_nosse_32_a4(ptr %p) #3 {
  %r = call i64 @read_32(ptr byval(%B32) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_nosse_32_a16(ptr %p) #3 {
  %r = call i64 @read_32(ptr byval(%B32) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_nosse_64_a8(ptr %p) #3 {
  %r = call i64 @read_64(ptr byval(%B64) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_slow32_32_a4(ptr %p) #4 {
  %r = call i64 @read_32(ptr byval(%B32) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_slow32_32_a16(ptr %p) #4 {
  %r = call i64 @read_32(ptr byval(%B32) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_slow32_64_a8(ptr %p) #4 {
  %r = call i64 @read_64(ptr byval(%B64) align 8 %p)
  ret i64 %r
}
define i64 @copy_byval_slow16_32_a4(ptr %p) #5 {
  %r = call i64 @read_32(ptr byval(%B32) align 4 %p)
  ret i64 %r
}
define i64 @copy_byval_slow16_32_a16(ptr %p) #5 {
  %r = call i64 @read_32(ptr byval(%B32) align 16 %p)
  ret i64 %r
}
define i64 @copy_byval_slow16_64_a8(ptr %p) #5 {
  %r = call i64 @read_64(ptr byval(%B64) align 8 %p)
  ret i64 %r
}
define i64 @copy_pair(ptr %p, ptr %q) #0 {
  %r = call i64 @read_pair(ptr byval(%B32) align 4 %p, ptr byval(%B32) align 4 %q)
  ret i64 %r
}
define float @copy_two_float(ptr %p, ptr %q) #0 {
  %a = call float @read_float(ptr byval(%B32) align 8 %p)
  %b = call float @read_float(ptr byval(%B32) align 8 %q)
  %r = fsub float %a, %b
  ret float %r
}
define i64 @copy_vector_arg(ptr %p) #0 {
  %r = call i64 @read_vector(<4 x i64> <i64 1, i64 2, i64 4, i64 8>, ptr byval(%B32) align 8 %p)
  ret i64 %r
}
define void @copy_intrinsic_avx2_16_a4(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %d, ptr align 4 %s, i64 16, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_16_a8(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %d, ptr align 8 %s, i64 16, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_16_a16(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %d, ptr align 16 %s, i64 16, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_16_a32(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 32 %d, ptr align 32 %s, i64 16, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_32_a4(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %d, ptr align 4 %s, i64 32, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_32_a8(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %d, ptr align 8 %s, i64 32, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_32_a16(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %d, ptr align 16 %s, i64 32, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_32_a32(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 32 %d, ptr align 32 %s, i64 32, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_48_a4(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %d, ptr align 4 %s, i64 48, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_48_a8(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %d, ptr align 8 %s, i64 48, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_48_a16(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %d, ptr align 16 %s, i64 48, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_48_a32(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 32 %d, ptr align 32 %s, i64 48, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_64_a4(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %d, ptr align 4 %s, i64 64, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_64_a8(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %d, ptr align 8 %s, i64 64, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_64_a16(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %d, ptr align 16 %s, i64 64, i1 false)
  ret void
}
define void @copy_intrinsic_avx2_64_a32(ptr %d, ptr %s) #0 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 32 %d, ptr align 32 %s, i64 64, i1 false)
  ret void
}
define void @move_intrinsic_avx2_16(ptr %d, ptr %s) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr align 1 %d, ptr align 1 %s, i64 16, i1 false)
  ret void
}
define void @move_intrinsic_avx2_32(ptr %d, ptr %s) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr align 1 %d, ptr align 1 %s, i64 32, i1 false)
  ret void
}
define void @move_intrinsic_avx2_48(ptr %d, ptr %s) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr align 1 %d, ptr align 1 %s, i64 48, i1 false)
  ret void
}
define void @move_intrinsic_avx2_64(ptr %d, ptr %s) #0 {
  call void @llvm.memmove.p0.p0.i64(ptr align 1 %d, ptr align 1 %s, i64 64, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_16_a4(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %d, ptr align 4 %s, i64 16, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_16_a8(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %d, ptr align 8 %s, i64 16, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_16_a16(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %d, ptr align 16 %s, i64 16, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_16_a32(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 32 %d, ptr align 32 %s, i64 16, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_32_a4(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %d, ptr align 4 %s, i64 32, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_32_a8(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %d, ptr align 8 %s, i64 32, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_32_a16(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %d, ptr align 16 %s, i64 32, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_32_a32(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 32 %d, ptr align 32 %s, i64 32, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_48_a4(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %d, ptr align 4 %s, i64 48, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_48_a8(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %d, ptr align 8 %s, i64 48, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_48_a16(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %d, ptr align 16 %s, i64 48, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_48_a32(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 32 %d, ptr align 32 %s, i64 48, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_64_a4(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 4 %d, ptr align 4 %s, i64 64, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_64_a8(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 8 %d, ptr align 8 %s, i64 64, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_64_a16(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 16 %d, ptr align 16 %s, i64 64, i1 false)
  ret void
}
define void @copy_intrinsic_sse2_64_a32(ptr %d, ptr %s) #1 {
  call void @llvm.memcpy.p0.p0.i64(ptr align 32 %d, ptr align 32 %s, i64 64, i1 false)
  ret void
}
define void @move_intrinsic_sse2_16(ptr %d, ptr %s) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr align 1 %d, ptr align 1 %s, i64 16, i1 false)
  ret void
}
define void @move_intrinsic_sse2_32(ptr %d, ptr %s) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr align 1 %d, ptr align 1 %s, i64 32, i1 false)
  ret void
}
define void @move_intrinsic_sse2_48(ptr %d, ptr %s) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr align 1 %d, ptr align 1 %s, i64 48, i1 false)
  ret void
}
define void @move_intrinsic_sse2_64(ptr %d, ptr %s) #1 {
  call void @llvm.memmove.p0.p0.i64(ptr align 1 %d, ptr align 1 %s, i64 64, i1 false)
  ret void
}
define void @copy_volatile(ptr %d, ptr %s) #0 {
  %s0 = getelementptr i8, ptr %s, i64 0
  %v0 = load volatile i64, ptr %s0, align 4
  %d0 = getelementptr i8, ptr %d, i64 0
  store volatile i64 %v0, ptr %d0, align 4
  %s1 = getelementptr i8, ptr %s, i64 8
  %v1 = load volatile i64, ptr %s1, align 4
  %d1 = getelementptr i8, ptr %d, i64 8
  store volatile i64 %v1, ptr %d1, align 4
  %s2 = getelementptr i8, ptr %s, i64 16
  %v2 = load volatile i64, ptr %s2, align 4
  %d2 = getelementptr i8, ptr %d, i64 16
  store volatile i64 %v2, ptr %d2, align 4
  %s3 = getelementptr i8, ptr %s, i64 24
  %v3 = load volatile i64, ptr %s3, align 4
  %d3 = getelementptr i8, ptr %d, i64 24
  store volatile i64 %v3, ptr %d3, align 4
  ret void
}

attributes #0 = { "target-features"="+avx2" "min-legal-vector-width"="0" }
attributes #1 = { "target-features"="+sse2,-avx,-avx2" }
attributes #2 = { "target-features"="+avx,-avx2" }
attributes #3 = { "target-features"="-sse,-sse2,-avx,-avx2" }
attributes #4 = { "target-features"="+avx2,+slow-unaligned-mem-32" }
attributes #5 = { "target-features"="+avx2,+slow-unaligned-mem-16" }

