; Independently written motif; no game source or data.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"
declare void @consume(ptr)
declare void @llvm.lifetime.start.p0(ptr)
declare void @llvm.lifetime.end.p0(ptr)
define void @conditional_frame(i1 %work) #0 {
entry:
  %buffer = alloca [4096 x i64], align 16
  call void @llvm.lifetime.start.p0(ptr %buffer)
  br i1 %work, label %use, label %exit
use:
  call void @consume(ptr %buffer)
  br label %exit
exit:
  call void @llvm.lifetime.end.p0(ptr %buffer)
  ret void
}

attributes #0 = { "target-cpu"="znver4" "target-features"="+avx,+avx2,+avx512f,+avx512vl,+avx512dq,+avx512bw,+sse4.1,+sse4.2,+bmi,+bmi2" }

; Contents SSA must retain the undefined version at a boundary after the
; symbolic address/readiness disappear. The early path does not use storage.
define i64 @conditional_contents(i1 %work, i64 %value) {
entry:
  %buffer = alloca [2 x i64], align 16
  call void @llvm.lifetime.start.p0(ptr %buffer)
  br i1 %work, label %use, label %exit
use:
  store volatile i64 %value, ptr %buffer, align 16
  %read = load volatile i64, ptr %buffer, align 16
  br label %exit
exit:
  %result = phi i64 [0, %entry], [%read, %use]
  call void @llvm.lifetime.end.p0(ptr %buffer)
  ret i64 %result
}
