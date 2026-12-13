target triple = "x86_64-unknown-linux-gnu"

declare <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64>, <8 x i64>, i8 immarg) #1
declare <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64>, <8 x i64>, <8 x i64>, i32 immarg) #1

; The ternary input is loaded before the arithmetic that computes its other
; inputs. With a serial call state the read cannot fold through those calls.
define void @fold_parallel_read(ptr %out, ptr %input, ptr %next) #0 {
  %data = load <8 x i64>, ptr %input, align 1
  %old = load <8 x i64>, ptr %next, align 1
  %lo = call <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64> %data, <8 x i64> <i64 1, i64 0, i64 1, i64 0, i64 1, i64 0, i64 1, i64 0>, i8 0)
  %hi = call <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64> %data, <8 x i64> <i64 0, i64 1, i64 0, i64 1, i64 0, i64 1, i64 0, i64 1>, i8 17)
  %merged = call <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64> %hi, <8 x i64> %lo, <8 x i64> %old, i32 150)
  store <8 x i64> %merged, ptr %out, align 1
  ret void
}

; A store still terminates the group. The computation must use the bytes
; read before this write even when the zero store aliases the read exactly.
define void @fold_preserve_write(ptr %out, ptr %input, ptr %next) #0 {
  %data = load <8 x i64>, ptr %input, align 1
  %old = load <8 x i64>, ptr %next, align 1
  store <8 x i64> zeroinitializer, ptr %next, align 1
  %lo = call <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64> %data, <8 x i64> <i64 1, i64 0, i64 1, i64 0, i64 1, i64 0, i64 1, i64 0>, i8 0)
  %hi = call <8 x i64> @llvm.x86.pclmulqdq.512(<8 x i64> %data, <8 x i64> <i64 0, i64 1, i64 0, i64 1, i64 0, i64 1, i64 0, i64 1>, i8 17)
  %merged = call <8 x i64> @llvm.x86.avx512.pternlog.q.512(<8 x i64> %hi, <8 x i64> %lo, <8 x i64> %old, i32 150)
  store <8 x i64> %merged, ptr %out, align 1
  ret void
}

attributes #0 = { "min-legal-vector-width"="0" "target-features"="+avx512f,+avx512vl,+vpclmulqdq,+prefer-256-bit" }
attributes #1 = { nounwind nosync willreturn memory(none) }
