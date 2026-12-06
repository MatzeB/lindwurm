target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare <8 x double> @llvm.masked.gather.v8f64.v8p0(<8 x ptr>, <8 x i1>, <8 x double>)
declare void @llvm.masked.scatter.v8f64.v8p0(<8 x double>, <8 x ptr>, <8 x i1>)

define void @column_scatter(ptr %src, ptr %dst) #0 {
  %indices = getelementptr [2 x double], ptr %src, <8 x i64> <i64 0, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7>
  %values = call <8 x double> @llvm.masked.gather.v8f64.v8p0(<8 x ptr> align 8 %indices, <8 x i1> splat (i1 true), <8 x double> poison)
  %scaled = fmul <8 x double> %values, splat (double 2.0)
  %outputs = getelementptr [2 x double], ptr %dst, <8 x i64> <i64 0, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7>
  call void @llvm.masked.scatter.v8f64.v8p0(<8 x double> %scaled, <8 x ptr> align 8 %outputs, <8 x i1> splat (i1 true))
  ret void
}

define void @column_packed(ptr %src, ptr %dst) #0 {
  %indices = getelementptr [2 x double], ptr %src, <8 x i64> <i64 0, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7>
  %values = call <8 x double> @llvm.masked.gather.v8f64.v8p0(<8 x ptr> align 8 %indices, <8 x i1> splat (i1 true), <8 x double> poison)
  %scaled = fmul <8 x double> %values, splat (double 2.0)
  store <8 x double> %scaled, ptr %dst, align 8
  ret void
}

attributes #0 = { "target-cpu"="znver5" }
