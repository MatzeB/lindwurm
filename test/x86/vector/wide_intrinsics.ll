target triple = "x86_64-unknown-linux-gnu"

declare <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64>, <8 x i64>, i8 immarg)
declare <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64>, <8 x i64>, <8 x i64>, i32 immarg)
declare <16 x i32> @llvm.x86.avx512.pternlog.d.512(<16 x i32>, <16 x i32>, <16 x i32>, i32 immarg)

define void @wide_pclmul(ptr %out, ptr %left, ptr %right) #0 {
  %a = load <8 x i64>, ptr %left, align 1
  %b = load <8 x i64>, ptr %right, align 1
  %r = call <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64> %a, <8 x i64> %b, i8 1)
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @wide_pternlog_q(ptr %out, ptr %first, ptr %second, ptr %third) #0 {
  %a = load <8 x i64>, ptr %first, align 1
  %b = load <8 x i64>, ptr %second, align 1
  %c = load <8 x i64>, ptr %third, align 1
  %r = call <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64> %a, <8 x i64> %b, <8 x i64> %c, i32 202)
  store <8 x i64> %r, ptr %out, align 1
  ret void
}

define void @wide_pternlog_d(ptr %out, ptr %first, ptr %second, ptr %third) #0 {
  %a = load <16 x i32>, ptr %first, align 1
  %b = load <16 x i32>, ptr %second, align 1
  %c = load <16 x i32>, ptr %third, align 1
  %r = call <16 x i32> @llvm.x86.avx512.pternlog.d.512(<16 x i32> %a, <16 x i32> %b, <16 x i32> %c, i32 202)
  store <16 x i32> %r, ptr %out, align 1
  ret void
}

attributes #0 = { "min-legal-vector-width"="0" "target-features"="+avx512f,+avx512vl,+vpclmulqdq,+prefer-256-bit" }
