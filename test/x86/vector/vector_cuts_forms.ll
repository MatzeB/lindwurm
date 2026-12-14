target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @bytes_shift_into_permute(ptr %in, ptr %index, ptr %out) #0 {
  %a = load <64 x i8>, ptr %in, align 1
  %i = load <64 x i8>, ptr %index, align 1
  %s = shl <64 x i8> %a, splat (i8 3)
  %r = call <64 x i8> @llvm.x86.avx512.permvar.qi.512(<64 x i8> %s, <64 x i8> %i)
  store <64 x i8> %r, ptr %out, align 1
  ret void
}

define void @dword_add_after_avx_max(ptr %p, ptr %q, ptr %out) #1 {
  %a = load <8 x float>, ptr %p, align 1
  %b = load <8 x float>, ptr %q, align 1
  %m = call <8 x float> @llvm.x86.avx.max.ps.256(<8 x float> %a, <8 x float> %b)
  %i = bitcast <8 x float> %m to <8 x i32>
  %j = add <8 x i32> %i, splat (i32 7)
  store <8 x i32> %j, ptr %out, align 1
  ret void
}

define <8 x i32> @avx_dword_add(<8 x i32> %a, <8 x i32> %b) #1 {
  %r = add <8 x i32> %a, %b
  ret <8 x i32> %r
}

define void @scatter(ptr %base, <16 x i32> %index, <16 x float> %data, i16 %bits) #0 {
  %m = bitcast i16 %bits to <16 x i1>
  call void @llvm.x86.avx512.mask.scatter.dps.512(ptr %base, <16 x i1> %m, <16 x i32> %index, <16 x float> %data, i32 4)
  ret void
}

define void @truncating_store(ptr %p, <4 x i64> %v, i8 %m) #0 {
  call void @llvm.x86.avx512.mask.pmovus.qd.mem.256(ptr %p, <4 x i64> %v, i8 %m)
  ret void
}

declare <64 x i8> @llvm.x86.avx512.permvar.qi.512(<64 x i8>, <64 x i8>)
declare <8 x float> @llvm.x86.avx.max.ps.256(<8 x float>, <8 x float>)
declare void @llvm.x86.avx512.mask.scatter.dps.512(ptr, <16 x i1>, <16 x i32>, <16 x float>, i32 immarg)
declare void @llvm.x86.avx512.mask.pmovus.qd.mem.256(ptr, <4 x i64>, i8)

attributes #0 = { nounwind "min-legal-vector-width"="512" "target-features"="+avx512f,+avx512bw,+avx512dq,+avx512vl,+avx512vbmi" }
attributes #1 = { nounwind "target-features"="+avx" }
