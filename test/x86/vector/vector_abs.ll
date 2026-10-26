; Lane-wise llvm.abs without a packed instruction: qwords before AVX-512,
; dwords without SSSE3. The feature string is replaced by cg.vector_abs.t.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare <2 x i64> @llvm.abs.v2i64(<2 x i64>, i1)
declare <4 x i64> @llvm.abs.v4i64(<4 x i64>, i1)
declare <4 x i32> @llvm.abs.v4i32(<4 x i32>, i1)
declare i64 @llvm.vector.reduce.add.v4i64(<4 x i64>)

define void @abs_v2i64(ptr %a, ptr %out) #0 {
  %x = load <2 x i64>, ptr %a
  %r = call <2 x i64> @llvm.abs.v2i64(<2 x i64> %x, i1 false)
  store <2 x i64> %r, ptr %out
  ret void
}

define void @abs_v4i64(ptr %a, ptr %out) #0 {
  %x = load <4 x i64>, ptr %a
  %r = call <4 x i64> @llvm.abs.v4i64(<4 x i64> %x, i1 true)
  store <4 x i64> %r, ptr %out
  ret void
}

define void @abs_v4i32(ptr %a, ptr %out) #0 {
  %x = load <4 x i32>, ptr %a
  %r = call <4 x i32> @llvm.abs.v4i32(<4 x i32> %x, i1 false)
  store <4 x i32> %r, ptr %out
  ret void
}

; The sum of absolute differences, as zstd's ZSTD_splitBlock has it.
define i64 @abs_difference_sum(ptr %a, ptr %b) #0 {
  %x = load <4 x i64>, ptr %a
  %y = load <4 x i64>, ptr %b
  %d = sub <4 x i64> %x, %y
  %r = call <4 x i64> @llvm.abs.v4i64(<4 x i64> %d, i1 true)
  %s = call i64 @llvm.vector.reduce.add.v4i64(<4 x i64> %r)
  ret i64 %s
}

attributes #0 = { nounwind "target-features"="+sse4.2,+avx2" }
