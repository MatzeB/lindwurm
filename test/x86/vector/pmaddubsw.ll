target triple = "x86_64-unknown-linux-gnu"

declare <8 x i16> @llvm.x86.ssse3.pmadd.ub.sw.128(<16 x i8>, <16 x i8>)
declare <16 x i16> @llvm.x86.avx2.pmadd.ub.sw(<32 x i8>, <32 x i8>)

define <8 x i16> @ssse3_reg(<16 x i8> %lhs, <16 x i8> %rhs) #0 {
  %result = call <8 x i16> @llvm.x86.ssse3.pmadd.ub.sw.128(<16 x i8> %lhs, <16 x i8> %rhs)
  ret <8 x i16> %result
}

define <8 x i16> @ssse3_memory(<16 x i8> %lhs, ptr %p) #0 {
  %rhs = load <16 x i8>, ptr %p, align 16
  %result = call <8 x i16> @llvm.x86.ssse3.pmadd.ub.sw.128(<16 x i8> %lhs, <16 x i8> %rhs)
  ret <8 x i16> %result
}

define <8 x i16> @ssse3_unaligned(<16 x i8> %lhs, ptr %p) #0 {
  %rhs = load <16 x i8>, ptr %p, align 1
  %result = call <8 x i16> @llvm.x86.ssse3.pmadd.ub.sw.128(<16 x i8> %lhs, <16 x i8> %rhs)
  ret <8 x i16> %result
}

define <8 x i16> @ssse3_first_source(ptr %p, <16 x i8> %rhs) #0 {
  %lhs = load <16 x i8>, ptr %p, align 16
  %result = call <8 x i16> @llvm.x86.ssse3.pmadd.ub.sw.128(<16 x i8> %lhs, <16 x i8> %rhs)
  ret <8 x i16> %result
}

define <8 x i16> @avx_reg(<16 x i8> %lhs, <16 x i8> %rhs) #1 {
  %result = call <8 x i16> @llvm.x86.ssse3.pmadd.ub.sw.128(<16 x i8> %lhs, <16 x i8> %rhs)
  ret <8 x i16> %result
}

define <8 x i16> @avx_memory(<16 x i8> %lhs, ptr %p) #1 {
  %rhs = load <16 x i8>, ptr %p, align 1
  %result = call <8 x i16> @llvm.x86.ssse3.pmadd.ub.sw.128(<16 x i8> %lhs, <16 x i8> %rhs)
  ret <8 x i16> %result
}

define <16 x i16> @avx2_reg(<32 x i8> %lhs, <32 x i8> %rhs) #2 {
  %result = call <16 x i16> @llvm.x86.avx2.pmadd.ub.sw(<32 x i8> %lhs, <32 x i8> %rhs)
  ret <16 x i16> %result
}

define <16 x i16> @avx2_memory(<32 x i8> %lhs, ptr %p) #2 {
  %rhs = load <32 x i8>, ptr %p, align 1
  %result = call <16 x i16> @llvm.x86.avx2.pmadd.ub.sw(<32 x i8> %lhs, <32 x i8> %rhs)
  ret <16 x i16> %result
}

define void @ssse3_runtime(ptr %out, ptr %a, ptr %b) #0 {
  %lhs = load <16 x i8>, ptr %a, align 16
  %rhs = load <16 x i8>, ptr %b, align 16
  %result = call <8 x i16> @llvm.x86.ssse3.pmadd.ub.sw.128(<16 x i8> %lhs, <16 x i8> %rhs)
  store <8 x i16> %result, ptr %out, align 1
  ret void
}

define void @avx_runtime(ptr %out, ptr %a, ptr %b) #1 {
  %lhs = load <16 x i8>, ptr %a, align 1
  %rhs = load <16 x i8>, ptr %b, align 1
  %result = call <8 x i16> @llvm.x86.ssse3.pmadd.ub.sw.128(<16 x i8> %lhs, <16 x i8> %rhs)
  store <8 x i16> %result, ptr %out, align 1
  ret void
}

define void @avx2_runtime(ptr %out, ptr %a, ptr %b) #2 {
  %lhs = load <32 x i8>, ptr %a, align 1
  %rhs = load <32 x i8>, ptr %b, align 1
  %result = call <16 x i16> @llvm.x86.avx2.pmadd.ub.sw(<32 x i8> %lhs, <32 x i8> %rhs)
  store <16 x i16> %result, ptr %out, align 1
  ret void
}

define <8 x i16> @ssse3_constants() #0 {
  %result = call <8 x i16> @llvm.x86.ssse3.pmadd.ub.sw.128(
    <16 x i8> <i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1>,
    <16 x i8> <i8 127, i8 127, i8 -128, i8 -128, i8 4, i8 -3, i8 1, i8 0, i8 127, i8 127, i8 -128, i8 -128, i8 4, i8 -3, i8 1, i8 0>)
  ret <8 x i16> %result
}

define <16 x i16> @avx2_constants() #2 {
  %result = call <16 x i16> @llvm.x86.avx2.pmadd.ub.sw(
    <32 x i8> <i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1>,
    <32 x i8> <i8 127, i8 127, i8 -128, i8 -128, i8 4, i8 -3, i8 1, i8 0, i8 127, i8 127, i8 -128, i8 -128, i8 4, i8 -3, i8 1, i8 0, i8 127, i8 127, i8 -128, i8 -128, i8 4, i8 -3, i8 1, i8 0, i8 127, i8 127, i8 -128, i8 -128, i8 4, i8 -3, i8 1, i8 0>)
  ret <16 x i16> %result
}

; The multiply can fold the original read only before the aliasing write.
define <8 x i16> @ssse3_before_store(<16 x i8> %lhs, ptr %p) #0 {
  %rhs = load <16 x i8>, ptr %p, align 16
  store <16 x i8> zeroinitializer, ptr %p, align 16
  %result = call <8 x i16> @llvm.x86.ssse3.pmadd.ub.sw.128(<16 x i8> %lhs, <16 x i8> %rhs)
  ret <8 x i16> %result
}

attributes #0 = { "target-features"="+ssse3,-avx" }
attributes #1 = { "target-features"="+ssse3,+avx" }
attributes #2 = { "target-features"="+avx2" }
