target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Bitcasts between float and vectors a target splits into lanes, built from
; and taken apart into integers, against their llc copies. The lowering is
; shared: test/x86/vector/short_vector_float_bitcasts_asm.mi has x86's.

define float @from_v2i16(i32 %a, i32 %b) {
  %x = trunc i32 %a to i16
  %y = trunc i32 %b to i16
  %v0 = insertelement <2 x i16> poison, i16 %x, i32 0
  %v = insertelement <2 x i16> %v0, i16 %y, i32 1
  %f = bitcast <2 x i16> %v to float
  ret float %f
}

define float @from_v4i8(i32 %a, i32 %b) {
  %x = trunc i32 %a to i8
  %y = trunc i32 %b to i8
  %z = lshr i32 %a, 8
  %zz = trunc i32 %z to i8
  %w = lshr i32 %b, 8
  %ww = trunc i32 %w to i8
  %v0 = insertelement <4 x i8> poison, i8 %x, i32 0
  %v1 = insertelement <4 x i8> %v0, i8 %y, i32 1
  %v2 = insertelement <4 x i8> %v1, i8 %zz, i32 2
  %v = insertelement <4 x i8> %v2, i8 %ww, i32 3
  %f = bitcast <4 x i8> %v to float
  ret float %f
}

define i32 @to_v2i16(float %f) {
  %v = bitcast float %f to <2 x i16>
  %x = extractelement <2 x i16> %v, i32 0
  %y = extractelement <2 x i16> %v, i32 1
  %xx = zext i16 %x to i32
  %yy = zext i16 %y to i32
  %s = mul i32 %yy, 3
  %r = add i32 %xx, %s
  ret i32 %r
}

define float @loaded_v2i16(ptr %p) {
  %v = load <2 x i16>, ptr %p, align 1
  %f = bitcast <2 x i16> %v to float
  ret float %f
}
