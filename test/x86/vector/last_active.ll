; Last-active extraction preserves the selected lane bits, or fallback.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare i32 @llvm.experimental.vector.extract.last.active.v4i32(<4 x i32>, <4 x i1>, i32)
declare double @llvm.experimental.vector.extract.last.active.v8f64(<8 x double>, <8 x i1>, double)
define i32 @last_i32(ptr %data, i32 %bits, i32 %fallback) {
entry:
  %values = load <4 x i32>, ptr %data, align 1
  %head = insertelement <4 x i32> poison, i32 %bits, i64 0
  %keys = shufflevector <4 x i32> %head, <4 x i32> poison, <4 x i32> zeroinitializer
  %selected = and <4 x i32> %keys, <i32 1, i32 2, i32 4, i32 8>
  %mask = icmp ne <4 x i32> %selected, zeroinitializer
  %r = call i32 @llvm.experimental.vector.extract.last.active.v4i32(<4 x i32> %values, <4 x i1> %mask, i32 %fallback)
  ret i32 %r
}
define i64 @last_f64(ptr %data, i32 %bits, i64 %fallback) {
entry:
  %values = load <8 x double>, ptr %data, align 1
  %head = insertelement <8 x i32> poison, i32 %bits, i64 0
  %keys = shufflevector <8 x i32> %head, <8 x i32> poison, <8 x i32> zeroinitializer
  %selected = and <8 x i32> %keys, <i32 1, i32 2, i32 4, i32 8, i32 16, i32 32, i32 64, i32 128>
  %mask = icmp ne <8 x i32> %selected, zeroinitializer
  %fp = bitcast i64 %fallback to double
  %r = call double @llvm.experimental.vector.extract.last.active.v8f64(<8 x double> %values, <8 x i1> %mask, double %fp)
  %result = bitcast double %r to i64
  ret i64 %result
}
