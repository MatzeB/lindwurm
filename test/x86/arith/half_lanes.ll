; `half` and `bfloat` lanes moved, selected and computed with, where the
; target has no such arithmetic: lanes are their i16 bits, and arithmetic
; converts to `float` and back (isel/half_promotion.py). half_lanes_check.ll
; runs these.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; `half` lanes out of a vector: to memory, as a result, at a variable index.
define void @store_lane_half_8_0(ptr %p, <8 x half> %a) #0 {
  %r = extractelement <8 x half> %a, i64 0
  store half %r, ptr %p
  ret void
}

define void @store_lane_half_8_3(ptr %p, <8 x half> %a) #0 {
  %r = extractelement <8 x half> %a, i64 3
  store half %r, ptr %p
  ret void
}

define void @store_lane_half_16_9(ptr %p, <16 x half> %a) #0 {
  %r = extractelement <16 x half> %a, i64 9
  store half %r, ptr %p
  ret void
}

define half @extract_half_8_0(<8 x half> %v) #0 {
e:
  %h = extractelement <8 x half> %v, i64 0
  ret half %h
}

define half @extract_half_16_15(<16 x half> %v) #0 {
e:
  %h = extractelement <16 x half> %v, i64 15
  ret half %h
}

define float @extract_extend_half_8_1(<8 x half> %v) #0 {
e:
  %h = extractelement <8 x half> %v, i64 1
  %f = fpext half %h to float
  ret float %f
}

define half @extract_variable_half_8(<8 x half> %v, i64 %i) #0 {
e:
  %h = extractelement <8 x half> %v, i64 %i
  ret half %h
}

; Into a vector: an argument, a load, at a variable index, in every lane.
define <8 x half> @insert_half_8_0(<8 x half> %v, half %x) #0 {
e:
  %r = insertelement <8 x half> %v, half %x, i64 0
  ret <8 x half> %r
}

define <8 x half> @insert_half_8_1(<8 x half> %v, half %x) #0 {
e:
  %r = insertelement <8 x half> %v, half %x, i64 1
  ret <8 x half> %r
}

define <8 x half> @insert_load_half_8_0(<8 x half> %v, ptr %p) #0 {
e:
  %x = load half, ptr %p
  %r = insertelement <8 x half> %v, half %x, i64 0
  ret <8 x half> %r
}

define <8 x half> @insert_variable_half_8(<8 x half> %v, half %x, i64 %i) #0 {
e:
  %r = insertelement <8 x half> %v, half %x, i64 %i
  ret <8 x half> %r
}

define <8 x half> @splat_half_8(half %x) #0 {
e:
  %a = insertelement <8 x half> poison, half %x, i64 0
  %r = shufflevector <8 x half> %a, <8 x half> poison, <8 x i32> zeroinitializer
  ret <8 x half> %r
}

; Block arguments, selects and calls.
define half @sphi_half(ptr %p, half %x, i1 %c) #0 {
e:
  br i1 %c, label %t, label %j
t:
  %l = load half, ptr %p
  br label %j
j:
  %r = phi half [%x,%e],[%l,%t]
  ret half %r
}

define <8 x half> @phi_half_8(ptr %p, <8 x half> %v, i1 %c) #0 {
e:
  br i1 %c, label %t, label %j
t:
  %l = load <8 x half>, ptr %p
  br label %j
j:
  %r = phi <8 x half> [%v,%e],[%l,%t]
  ret <8 x half> %r
}

define <8 x half> @select_half_8(<8 x half> %a, <8 x half> %v, i1 %c) #0 {
e:
  %r = select i1 %c, <8 x half> %a, <8 x half> %v
  ret <8 x half> %r
}

; Signs and bits.
define <8 x half> @fabs_half_8(<8 x half> %v) #0 {
e:
  %r = call <8 x half> @llvm.fabs.v8f16(<8 x half> %v)
  ret <8 x half> %r
}

define <8 x half> @copysign_half_8(<8 x half> %a0, <8 x half> %a1) #0 {
  %r = call <8 x half> @llvm.copysign.v8f16(<8 x half> %a0, <8 x half> %a1)
  ret <8 x half> %r
}

define <8 x i16> @to_bits_half_8(<8 x half> %v) #0 {
e:
  %r = bitcast <8 x half> %v to <8 x i16>
  ret <8 x i16> %r
}

define <8 x half> @from_bits_half_8(<8 x i16> %v) #0 {
e:
  %r = bitcast <8 x i16> %v to <8 x half>
  ret <8 x half> %r
}

; Arithmetic, through `float`.
define half @frem_half(half %a, half %b) #0 {
  %r = frem half %a, %b
  ret half %r
}

define <8 x half> @sqrt_half_8(<8 x half> %a0) #0 {
  %r = call <8 x half> @llvm.sqrt.v8f16(<8 x half> %a0)
  ret <8 x half> %r
}

define half @floor_half(half %a0) #0 {
  %r = call half @llvm.floor.f16(half %a0)
  ret half %r
}

define <8 x half> @maxnum_half_8(<8 x half> %a0, <8 x half> %a1) #0 {
  %r = call <8 x half> @llvm.maxnum.v8f16(<8 x half> %a0, <8 x half> %a1)
  ret <8 x half> %r
}

define <8 x half> @fmuladd_half_8(<8 x half> %a0, <8 x half> %a1, <8 x half> %a2) #0 {
  %r = call <8 x half> @llvm.fmuladd.v8f16(<8 x half> %a0, <8 x half> %a1, <8 x half> %a2)
  ret <8 x half> %r
}

define half @sitofp_half_i32(i32 %a) #0 {
  %r = sitofp i32 %a to half
  ret half %r
}

define <8 x half> @uitofp_half_8_i16(<8 x i16> %a) #0 {
  %r = uitofp <8 x i16> %a to <8 x half>
  ret <8 x half> %r
}

define i64 @fptosi_half_i64(half %a) #0 {
  %r = fptosi half %a to i64
  ret i64 %r
}

define <8 x i16> @fptosi_half_8_i16(<8 x half> %a) #0 {
  %r = fptosi <8 x half> %a to <8 x i16>
  ret <8 x i16> %r
}

; `bfloat` lanes out of a vector: to memory, as a result, at a variable index.
define void @store_lane_bfloat_8_0(ptr %p, <8 x bfloat> %a) #0 {
  %r = extractelement <8 x bfloat> %a, i64 0
  store bfloat %r, ptr %p
  ret void
}

define void @store_lane_bfloat_8_3(ptr %p, <8 x bfloat> %a) #0 {
  %r = extractelement <8 x bfloat> %a, i64 3
  store bfloat %r, ptr %p
  ret void
}

define void @store_lane_bfloat_16_9(ptr %p, <16 x bfloat> %a) #0 {
  %r = extractelement <16 x bfloat> %a, i64 9
  store bfloat %r, ptr %p
  ret void
}

define bfloat @extract_bfloat_8_0(<8 x bfloat> %v) #0 {
e:
  %h = extractelement <8 x bfloat> %v, i64 0
  ret bfloat %h
}

define bfloat @extract_bfloat_16_15(<16 x bfloat> %v) #0 {
e:
  %h = extractelement <16 x bfloat> %v, i64 15
  ret bfloat %h
}

define float @extract_extend_bfloat_8_1(<8 x bfloat> %v) #0 {
e:
  %h = extractelement <8 x bfloat> %v, i64 1
  %f = fpext bfloat %h to float
  ret float %f
}

define bfloat @extract_variable_bfloat_8(<8 x bfloat> %v, i64 %i) #0 {
e:
  %h = extractelement <8 x bfloat> %v, i64 %i
  ret bfloat %h
}

; Into a vector: an argument, a load, at a variable index, in every lane.
define <8 x bfloat> @insert_bfloat_8_0(<8 x bfloat> %v, bfloat %x) #0 {
e:
  %r = insertelement <8 x bfloat> %v, bfloat %x, i64 0
  ret <8 x bfloat> %r
}

define <8 x bfloat> @insert_bfloat_8_1(<8 x bfloat> %v, bfloat %x) #0 {
e:
  %r = insertelement <8 x bfloat> %v, bfloat %x, i64 1
  ret <8 x bfloat> %r
}

define <8 x bfloat> @insert_load_bfloat_8_0(<8 x bfloat> %v, ptr %p) #0 {
e:
  %x = load bfloat, ptr %p
  %r = insertelement <8 x bfloat> %v, bfloat %x, i64 0
  ret <8 x bfloat> %r
}

define <8 x bfloat> @insert_variable_bfloat_8(<8 x bfloat> %v, bfloat %x, i64 %i) #0 {
e:
  %r = insertelement <8 x bfloat> %v, bfloat %x, i64 %i
  ret <8 x bfloat> %r
}

define <8 x bfloat> @splat_bfloat_8(bfloat %x) #0 {
e:
  %a = insertelement <8 x bfloat> poison, bfloat %x, i64 0
  %r = shufflevector <8 x bfloat> %a, <8 x bfloat> poison, <8 x i32> zeroinitializer
  ret <8 x bfloat> %r
}

; Block arguments, selects and calls.
define bfloat @sphi_bfloat(ptr %p, bfloat %x, i1 %c) #0 {
e:
  br i1 %c, label %t, label %j
t:
  %l = load bfloat, ptr %p
  br label %j
j:
  %r = phi bfloat [%x,%e],[%l,%t]
  ret bfloat %r
}

define <8 x bfloat> @phi_bfloat_8(ptr %p, <8 x bfloat> %v, i1 %c) #0 {
e:
  br i1 %c, label %t, label %j
t:
  %l = load <8 x bfloat>, ptr %p
  br label %j
j:
  %r = phi <8 x bfloat> [%v,%e],[%l,%t]
  ret <8 x bfloat> %r
}

define <8 x bfloat> @select_bfloat_8(<8 x bfloat> %a, <8 x bfloat> %v, i1 %c) #0 {
e:
  %r = select i1 %c, <8 x bfloat> %a, <8 x bfloat> %v
  ret <8 x bfloat> %r
}

; Signs and bits.
define <8 x bfloat> @fabs_bfloat_8(<8 x bfloat> %v) #0 {
e:
  %r = call <8 x bfloat> @llvm.fabs.v8bf16(<8 x bfloat> %v)
  ret <8 x bfloat> %r
}

define <8 x bfloat> @copysign_bfloat_8(<8 x bfloat> %a0, <8 x bfloat> %a1) #0 {
  %r = call <8 x bfloat> @llvm.copysign.v8bf16(<8 x bfloat> %a0, <8 x bfloat> %a1)
  ret <8 x bfloat> %r
}

define <8 x i16> @to_bits_bfloat_8(<8 x bfloat> %v) #0 {
e:
  %r = bitcast <8 x bfloat> %v to <8 x i16>
  ret <8 x i16> %r
}

define <8 x bfloat> @from_bits_bfloat_8(<8 x i16> %v) #0 {
e:
  %r = bitcast <8 x i16> %v to <8 x bfloat>
  ret <8 x bfloat> %r
}

; Arithmetic, through `float`.
define bfloat @frem_bfloat(bfloat %a, bfloat %b) #0 {
  %r = frem bfloat %a, %b
  ret bfloat %r
}

define <8 x bfloat> @sqrt_bfloat_8(<8 x bfloat> %a0) #0 {
  %r = call <8 x bfloat> @llvm.sqrt.v8bf16(<8 x bfloat> %a0)
  ret <8 x bfloat> %r
}

define bfloat @floor_bfloat(bfloat %a0) #0 {
  %r = call bfloat @llvm.floor.bf16(bfloat %a0)
  ret bfloat %r
}

define <8 x bfloat> @maxnum_bfloat_8(<8 x bfloat> %a0, <8 x bfloat> %a1) #0 {
  %r = call <8 x bfloat> @llvm.maxnum.v8bf16(<8 x bfloat> %a0, <8 x bfloat> %a1)
  ret <8 x bfloat> %r
}

define <8 x bfloat> @fmuladd_bfloat_8(<8 x bfloat> %a0, <8 x bfloat> %a1, <8 x bfloat> %a2) #0 {
  %r = call <8 x bfloat> @llvm.fmuladd.v8bf16(<8 x bfloat> %a0, <8 x bfloat> %a1, <8 x bfloat> %a2)
  ret <8 x bfloat> %r
}

define bfloat @sitofp_bfloat_i32(i32 %a) #0 {
  %r = sitofp i32 %a to bfloat
  ret bfloat %r
}

define <8 x bfloat> @uitofp_bfloat_8_i16(<8 x i16> %a) #0 {
  %r = uitofp <8 x i16> %a to <8 x bfloat>
  ret <8 x bfloat> %r
}

define i64 @fptosi_bfloat_i64(bfloat %a) #0 {
  %r = fptosi bfloat %a to i64
  ret i64 %r
}

define <8 x i16> @fptosi_bfloat_8_i16(<8 x bfloat> %a) #0 {
  %r = fptosi <8 x bfloat> %a to <8 x i16>
  ret <8 x i16> %r
}

; Through `double`, which rounds once.
define <8 x half> @fma_half_8(<8 x half> %a0, <8 x half> %a1, <8 x half> %a2) #0 {
  %r = call <8 x half> @llvm.fma.v8f16(<8 x half> %a0, <8 x half> %a1, <8 x half> %a2)
  ret <8 x half> %r
}

declare <8 x bfloat> @llvm.copysign.v8bf16(<8 x bfloat>, <8 x bfloat>)
declare <8 x bfloat> @llvm.fabs.v8bf16(<8 x bfloat>)
declare <8 x bfloat> @llvm.fmuladd.v8bf16(<8 x bfloat>, <8 x bfloat>, <8 x bfloat>)
declare <8 x bfloat> @llvm.maxnum.v8bf16(<8 x bfloat>, <8 x bfloat>)
declare <8 x bfloat> @llvm.sqrt.v8bf16(<8 x bfloat>)
declare <8 x half> @llvm.copysign.v8f16(<8 x half>, <8 x half>)
declare <8 x half> @llvm.fabs.v8f16(<8 x half>)
declare <8 x half> @llvm.fma.v8f16(<8 x half>, <8 x half>, <8 x half>)
declare <8 x half> @llvm.fmuladd.v8f16(<8 x half>, <8 x half>, <8 x half>)
declare <8 x half> @llvm.maxnum.v8f16(<8 x half>, <8 x half>)
declare <8 x half> @llvm.sqrt.v8f16(<8 x half>)
declare bfloat @llvm.floor.bf16(bfloat)
declare half @llvm.floor.f16(half)

attributes #0 = { "target-cpu"="haswell" }
