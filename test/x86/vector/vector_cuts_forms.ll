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
declare void @llvm.x86.avx512.mask.scatter.dps.512(ptr, <16 x i1>, <16 x i32>, <16 x float>, i32 immarg)
declare void @llvm.x86.avx512.mask.pmovus.qd.mem.256(ptr, <4 x i64>, i8)

attributes #0 = { nounwind "min-legal-vector-width"="512" "target-features"="+avx512f,+avx512bw,+avx512dq,+avx512vl,+avx512vbmi" }
