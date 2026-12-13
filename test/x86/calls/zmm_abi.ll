; Vectors of 33 to 64 bytes as arguments and results with AVX-512: one ZMM
; register each, the floating-point register in turn, as llc passes them;
; masks `<N x i1>` in a vector of promoted lanes. zmm_abi_check.ll calls these
; and defines the ext_* functions they call; cg.zmm_abi.t links either side
; built by llpc with the other built by llc too.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; One register each, in order, and the result in ZMM0.
define <16 x i32> @sub_i32(<16 x i32> %a, <16 x i32> %b) #0 {
  %r = sub <16 x i32> %a, %b
  ret <16 x i32> %r
}

define <8 x double> @fdiv_double(<8 x double> %a, <8 x double> %b) #0 {
  %r = fdiv <8 x double> %a, %b
  ret <8 x double> %r
}

define <64 x i8> @add_i8(<64 x i8> %a, <64 x i8> %b) #0 {
  %r = add <64 x i8> %a, %b
  ret <64 x i8> %r
}

define <32 x half> @fma_half(<32 x half> %a0, <32 x half> %a1, <32 x half> %a2) #0 {
  %r = call <32 x half> @llvm.fma.v32f16(<32 x half> %a0, <32 x half> %a1, <32 x half> %a2)
  ret <32 x half> %r
}

; Calls with ZMM arguments and results; %a lives across.
define <16 x i32> @call_i32(<16 x i32> %a, <16 x i32> %b) #0 {
  %r = call <16 x i32> @ext_i32(<16 x i32> %b, <16 x i32> %a)
  %s = add <16 x i32> %r, %a
  ret <16 x i32> %s
}

define <8 x double> @call_double(<8 x double> %a, <8 x double> %b) #0 {
  %r = call <8 x double> @ext_double(<8 x double> %b, <8 x double> %a)
  %s = fadd <8 x double> %r, %a
  ret <8 x double> %s
}

define <64 x i8> @call_i8(<64 x i8> %a, <64 x i8> %b) #0 {
  %r = call <64 x i8> @ext_i8(<64 x i8> %b, <64 x i8> %a)
  %s = add <64 x i8> %r, %a
  ret <64 x i8> %s
}

; Scalars among the vectors, and a block argument.
define <32 x i16> @insert1_i16(<32 x i16> %a, i16 %x) #0 {
  %r = insertelement <32 x i16> %a, i16 %x, i64 1
  ret <32 x i16> %r
}

define <64 x i8> @insertv_i8(<64 x i8> %a, i8 %x, i64 %i) #0 {
  %r = insertelement <64 x i8> %a, i8 %x, i64 %i
  ret <64 x i8> %r
}

define <16 x float> @phi_float(<16 x float> %a, ptr %p, i1 %c) #0 {
e:
  br i1 %c, label %t, label %j
t:
  %l = load <16 x float>, ptr %p, align 1
  br label %j
j:
  %r = phi <16 x float> [%a,%e],[%l,%t]
  ret <16 x float> %r
}

define <8 x i64> @select_one_i64(<8 x i64> %a, <8 x i64> %b, i1 %c) #0 {
  %r = select i1 %c, <8 x i64> %a, <8 x i64> %b
  ret <8 x i64> %r
}

; Masks as arguments: lanes of the promoted vector.
define <64 x i8> @select_i8(<64 x i8> %a, <64 x i8> %b, <64 x i1> %c) #0 {
  %r = select <64 x i1> %c, <64 x i8> %a, <64 x i8> %b
  ret <64 x i8> %r
}

define <16 x i32> @select_i32(<16 x i32> %a, <16 x i32> %b, <16 x i1> %c) #0 {
  %r = select <16 x i1> %c, <16 x i32> %a, <16 x i32> %b
  ret <16 x i32> %r
}

define <8 x i64> @select_i64(<8 x i64> %a, <8 x i64> %b, <8 x i1> %c) #0 {
  %r = select <8 x i1> %c, <8 x i64> %a, <8 x i64> %b
  ret <8 x i64> %r
}

; A mask from a general register.
define <64 x i8> @select_bits_i8(<64 x i8> %a, <64 x i8> %b, i64 %m) #0 {
  %c = bitcast i64 %m to <64 x i1>
  %r = select <64 x i1> %c, <64 x i8> %a, <64 x i8> %b
  ret <64 x i8> %r
}

; Arguments of 32 bytes, the result wider, and the reverse.
define <32 x i16> @zext_i8_i16(<32 x i8> %a) #0 {
  %r = zext <32 x i8> %a to <32 x i16>
  ret <32 x i16> %r
}

define <16 x i16> @trunc_i32_i16(<16 x i32> %a) #0 {
  %r = trunc <16 x i32> %a to <16 x i16>
  ret <16 x i16> %r
}

define <16 x i32> @shcat_i32(<8 x i32> %a, <8 x i32> %b) #0 {
  %r = shufflevector <8 x i32> %a, <8 x i32> %b, <16 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15>
  ret <16 x i32> %r
}

define <32 x i8> @shhi_i8(<64 x i8> %a, <64 x i8> %b) #0 {
  %r = shufflevector <64 x i8> %a, <64 x i8> %b, <32 x i32> <i32 32, i32 33, i32 34, i32 35, i32 36, i32 37, i32 38, i32 39, i32 40, i32 41, i32 42, i32 43, i32 44, i32 45, i32 46, i32 47, i32 48, i32 49, i32 50, i32 51, i32 52, i32 53, i32 54, i32 55, i32 56, i32 57, i32 58, i32 59, i32 60, i32 61, i32 62, i32 63>
  ret <32 x i8> %r
}

; Operations without a 512-bit instruction, in narrower chunks of the
; argument.
define <64 x i8> @mul_i8(<64 x i8> %a, <64 x i8> %b) #0 {
  %r = mul <64 x i8> %a, %b
  ret <64 x i8> %r
}

define <64 x i8> @shl3_i8(<64 x i8> %a) #0 {
  %r = shl <64 x i8> %a, splat (i8 3)
  ret <64 x i8> %r
}

define <16 x i32> @bswap_i32(<16 x i32> %a) #0 {
  %r = call <16 x i32> @llvm.bswap.v16i32(<16 x i32> %a)
  ret <16 x i32> %r
}

define <64 x i8> @bitreverse_i8(<64 x i8> %a) #0 {
  %r = call <64 x i8> @llvm.bitreverse.v64i8(<64 x i8> %a)
  ret <64 x i8> %r
}

define <32 x i16> @ctpop_i16(<32 x i16> %a) #0 {
  %r = call <32 x i16> @llvm.ctpop.v32i16(<32 x i16> %a)
  ret <32 x i16> %r
}

define i8 @redumax_i8(<64 x i8> %a) #0 {
  %r = call i8 @llvm.vector.reduce.umax.v64i8(<64 x i8> %a)
  ret i8 %r
}

define i16 @redadd_i16(<32 x i16> %a) #0 {
  %r = call i16 @llvm.vector.reduce.add.v32i16(<32 x i16> %a)
  ret i16 %r
}

define <16 x i32> @uadd_sat_i32(<16 x i32> %a, <16 x i32> %b) #0 {
  %r = call <16 x i32> @llvm.uadd.sat.v16i32(<16 x i32> %a, <16 x i32> %b)
  ret <16 x i32> %r
}

define <64 x i8> @shrand2_i8(<64 x i8> %a, <64 x i8> %b) #0 {
  %r = shufflevector <64 x i8> %a, <64 x i8> %b, <64 x i32> <i32 64, i32 21, i32 5, i32 65, i32 120, i32 74, i32 5, i32 29, i32 89, i32 18, i32 113, i32 39, i32 10, i32 42, i32 56, i32 64, i32 7, i32 48, i32 81, i32 109, i32 39, i32 82, i32 91, i32 48, i32 37, i32 14, i32 93, i32 110, i32 85, i32 122, i32 101, i32 116, i32 121, i32 46, i32 84, i32 107, i32 0, i32 88, i32 37, i32 10, i32 77, i32 35, i32 42, i32 64, i32 37, i32 35, i32 87, i32 122, i32 85, i32 89, i32 36, i32 109, i32 98, i32 83, i32 69, i32 29, i32 20, i32 98, i32 40, i32 30, i32 91, i32 10, i32 124, i32 58>
  ret <64 x i8> %r
}

; Masks as arguments and results of functions and calls.
define <2 x i1> @mask_2(<2 x i1> %a, <2 x i1> %b) #0 {
  %c = call <2 x i1> @ext_mask2(<2 x i1> %b, <2 x i1> %a)
  %r = xor <2 x i1> %c, %a
  ret <2 x i1> %r
}

define <4 x i1> @mask_4(<4 x i1> %a, <4 x i1> %b) #0 {
  %c = call <4 x i1> @ext_mask4(<4 x i1> %b, <4 x i1> %a)
  %r = xor <4 x i1> %c, %a
  ret <4 x i1> %r
}

define <8 x i1> @mask_8(<8 x i1> %a, <8 x i1> %b) #0 {
  %c = call <8 x i1> @ext_mask8(<8 x i1> %b, <8 x i1> %a)
  %r = xor <8 x i1> %c, %a
  ret <8 x i1> %r
}

define <16 x i1> @mask_16(<16 x i1> %a, <16 x i1> %b) #0 {
  %c = call <16 x i1> @ext_mask16(<16 x i1> %b, <16 x i1> %a)
  %r = xor <16 x i1> %c, %a
  ret <16 x i1> %r
}

define <32 x i1> @mask_32(<32 x i1> %a, <32 x i1> %b) #0 {
  %c = call <32 x i1> @ext_mask32(<32 x i1> %b, <32 x i1> %a)
  %r = xor <32 x i1> %c, %a
  ret <32 x i1> %r
}

define <64 x i1> @mask_64(<64 x i1> %a, <64 x i1> %b) #0 {
  %c = call <64 x i1> @ext_mask64(<64 x i1> %b, <64 x i1> %a)
  %r = xor <64 x i1> %c, %a
  ret <64 x i1> %r
}

declare <16 x i1> @ext_mask16(<16 x i1>, <16 x i1>) #0
declare <16 x i32> @ext_i32(<16 x i32>, <16 x i32>) #0
declare <16 x i32> @llvm.bswap.v16i32(<16 x i32>)
declare <16 x i32> @llvm.uadd.sat.v16i32(<16 x i32>, <16 x i32>)
declare <2 x i1> @ext_mask2(<2 x i1>, <2 x i1>) #0
declare <32 x half> @llvm.fma.v32f16(<32 x half>, <32 x half>, <32 x half>)
declare <32 x i16> @llvm.ctpop.v32i16(<32 x i16>)
declare <32 x i1> @ext_mask32(<32 x i1>, <32 x i1>) #0
declare <4 x i1> @ext_mask4(<4 x i1>, <4 x i1>) #0
declare <64 x i1> @ext_mask64(<64 x i1>, <64 x i1>) #0
declare <64 x i8> @ext_i8(<64 x i8>, <64 x i8>) #0
declare <64 x i8> @llvm.bitreverse.v64i8(<64 x i8>)
declare <8 x double> @ext_double(<8 x double>, <8 x double>) #0
declare <8 x i1> @ext_mask8(<8 x i1>, <8 x i1>) #0
declare i16 @llvm.vector.reduce.add.v32i16(<32 x i16>)
declare i8 @llvm.vector.reduce.umax.v64i8(<64 x i8>)

attributes #0 = { "target-cpu"="znver4" }
