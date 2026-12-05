target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare <16 x float> @llvm.masked.load.v16f32.p0(ptr, <16 x i1>, <16 x float>)
declare void @llvm.masked.store.v16f32.p0(<16 x float>, ptr, <16 x i1>)

define void @masked_select_chain(ptr %dst, ptr %src, ptr %flags, i1 %enabled) #0 {
  %v = load <16 x i8>, ptr %flags
  %has_dst = icmp ne <16 x i8> %v, zeroinitializer
  %has_src = icmp slt <16 x i8> %v, zeroinitializer
  %want_load = and <16 x i1> %has_dst, %has_src
  %loaded = call <16 x float> @llvm.masked.load.v16f32.p0(ptr %src, <16 x i1> %want_load, <16 x float> zeroinitializer)
  %values = select i1 %enabled, <16 x float> %loaded, <16 x float> splat (float 1.0)
  call void @llvm.masked.store.v16f32.p0(<16 x float> %values, ptr %dst, <16 x i1> %has_dst)
  ret void
}

attributes #0 = { "target-cpu"="x86-64-v3" }
