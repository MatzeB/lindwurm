target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define <16 x i8> @to_bytes(i128 %x) {
  %r = bitcast i128 %x to <16 x i8>
  ret <16 x i8> %r
}

define i128 @from_bytes(<16 x i8> %x) {
  %r = bitcast <16 x i8> %x to i128
  ret i128 %r
}

define <8 x i16> @to_shorts(i128 %x) {
  %r = bitcast i128 %x to <8 x i16>
  ret <8 x i16> %r
}

define i128 @from_shorts(<8 x i16> %x) {
  %r = bitcast <8 x i16> %x to i128
  ret i128 %r
}

define <4 x i32> @to_ints(i128 %x) {
  %r = bitcast i128 %x to <4 x i32>
  ret <4 x i32> %r
}

define i128 @from_ints(<4 x i32> %x) {
  %r = bitcast <4 x i32> %x to i128
  ret i128 %r
}

define <2 x i64> @to_words(i128 %x) {
  %r = bitcast i128 %x to <2 x i64>
  ret <2 x i64> %r
}

define i128 @from_words(<2 x i64> %x) {
  %r = bitcast <2 x i64> %x to i128
  ret i128 %r
}

define <4 x float> @to_floats(i128 %x) {
  %r = bitcast i128 %x to <4 x float>
  ret <4 x float> %r
}

define i128 @from_floats(<4 x float> %x) {
  %r = bitcast <4 x float> %x to i128
  ret i128 %r
}

define <2 x double> @to_doubles(i128 %x) {
  %r = bitcast i128 %x to <2 x double>
  ret <2 x double> %r
}

define i128 @from_doubles(<2 x double> %x) {
  %r = bitcast <2 x double> %x to i128
  ret i128 %r
}

define i128 @sum_bytes(i128 %a, i128 %b) {
  %av = bitcast i128 %a to <16 x i8>
  %bv = bitcast i128 %b to <16 x i8>
  %sum = add <16 x i8> %av, %bv
  %r = bitcast <16 x i8> %sum to i128
  ret i128 %r
}

define i128 @reverse_ints(i128 %x) {
  %v = bitcast i128 %x to <4 x i32>
  %reversed = shufflevector <4 x i32> %v, <4 x i32> poison, <4 x i32> <i32 3, i32 2, i32 1, i32 0>
  %r = bitcast <4 x i32> %reversed to i128
  ret i128 %r
}

define i128 @single_lane(i128 %x) {
  %v = bitcast i128 %x to <1 x i128>
  %sum = add <1 x i128> %v, %v
  %r = bitcast <1 x i128> %sum to i128
  ret i128 %r
}

define i128 @clear_mask_bit(i128 %x) {
  %v = bitcast i128 %x to <128 x i1>
  %changed = insertelement <128 x i1> %v, i1 false, i32 63
  %r = bitcast <128 x i1> %changed to i128
  ret i128 %r
}

define <2 x i64> @constant_vector() {
  ret <2 x i64> bitcast (i128 1512366075204170947332355369683137040 to <2 x i64>)
}

define i128 @constant_integer() {
  ret i128 bitcast (<4 x i32> <i32 1985229328, i32 -19088744, i32 -1985229329, i32 19088743> to i128)
}

define <2 x double> @nested_constant() {
  ret <2 x double> bitcast (i128 bitcast (<4 x i32> <i32 1985229328, i32 -19088744, i32 -1985229329, i32 19088743> to i128) to <2 x double>)
}
