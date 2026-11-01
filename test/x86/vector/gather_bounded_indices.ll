; Hand-written table lookups: dword indices must have signed i32 semantics.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr>, i32, <4 x i1>, <4 x i32>)

; nneg makes sign and zero extension equivalent, even after a permutation.
define void @lookup_nneg(ptr %base, ptr %input, ptr %out) "target-cpu"="haswell" "target-features"="+fast-gather" {
  %x = load <4 x i32>, ptr %input, align 4
  %permuted = shufflevector <4 x i32> %x, <4 x i32> poison, <4 x i32> <i32 3, i32 0, i32 1, i32 2>
  %index = zext nneg <4 x i32> %permuted to <4 x i64>
  %p = getelementptr i32, ptr %base, <4 x i64> %index
  %result = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %p, i32 4, <4 x i1> splat (i1 true), <4 x i32> poison)
  store <4 x i32> %result, ptr %out, align 4
  ret void
}

; Without nneg, the source's known bits can establish the same bound.
define void @lookup_byte(ptr %base, ptr %input, ptr %out) "target-cpu"="haswell" "target-features"="+fast-gather" {
  %x = load <4 x i32>, ptr %input, align 4
  %byte = and <4 x i32> %x, splat (i32 255)
  %index = zext <4 x i32> %byte to <4 x i64>
  %p = getelementptr i32, ptr %base, <4 x i64> %index
  %result = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %p, i32 4, <4 x i1> splat (i1 true), <4 x i32> poison)
  store <4 x i32> %result, ptr %out, align 4
  ret void
}

; An arithmetic shift proves the signed bound, including negative indices.
define void @lookup_signed(ptr %base, ptr %input, ptr %out) "target-cpu"="haswell" "target-features"="+fast-gather" {
  %x = load <4 x i64>, ptr %input, align 8
  %index = ashr <4 x i64> %x, splat (i64 33)
  %p = getelementptr i32, ptr %base, <4 x i64> %index
  %result = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %p, i32 4, <4 x i1> splat (i1 true), <4 x i32> poison)
  store <4 x i32> %result, ptr %out, align 4
  ret void
}

; The unsigned boundary is not safe: bit 31 may be set.
define void @lookup_unsigned(ptr %base, ptr %input, ptr %out) "target-cpu"="haswell" "target-features"="+fast-gather" {
  %x = load <4 x i32>, ptr %input, align 4
  %index = zext <4 x i32> %x to <4 x i64>
  %p = getelementptr i32, ptr %base, <4 x i64> %index
  %result = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %p, i32 4, <4 x i1> splat (i1 true), <4 x i32> poison)
  store <4 x i32> %result, ptr %out, align 4
  ret void
}

; A 32-bit unsigned bound still exceeds the signed dword gather range.
define void @lookup_unsigned_shift(ptr %base, ptr %input, ptr %out) "target-cpu"="haswell" "target-features"="+fast-gather" {
  %x = load <4 x i64>, ptr %input, align 8
  %index = lshr <4 x i64> %x, splat (i64 32)
  %p = getelementptr i32, ptr %base, <4 x i64> %index
  %result = call <4 x i32> @llvm.masked.gather.v4i32.v4p0(<4 x ptr> %p, i32 4, <4 x i1> splat (i1 true), <4 x i32> poison)
  store <4 x i32> %result, ptr %out, align 4
  ret void
}
