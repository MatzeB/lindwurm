; 64-bit lane multiplies as AVX-512DQ's vpmullq, rotates as AVX-512's
; vprol/vpror, and funnel shifts by a constant as two shifts and an or, as
; llc selects them. qword_multiply_rotate_asm.mi holds the assembly,
; qword_multiply_rotate_check.ll checks the results.
target triple = "x86_64-unknown-linux-gnu"

define <2 x i64> @multiply2(<2 x i64> %a, <2 x i64> %b) #0 {
  %r = mul <2 x i64> %a, %b
  ret <2 x i64> %r
}

define <4 x i64> @multiply4(<4 x i64> %a, <4 x i64> %b) #0 {
  %r = mul <4 x i64> %a, %b
  ret <4 x i64> %r
}

define <4 x i64> @multiply4_load(ptr %p, <4 x i64> %b) #0 {
  %a = load <4 x i64>, ptr %p
  %r = mul <4 x i64> %a, %b
  ret <4 x i64> %r
}

define <2 x i64> @multiply2_constant(<2 x i64> %a) #0 {
  %r = mul <2 x i64> %a, <i64 -7046029288634856825, i64 -7046029288634856825>
  ret <2 x i64> %r
}

; Without AVX-512DQ: three pmuludq.
define <2 x i64> @multiply2_avx2(<2 x i64> %a, <2 x i64> %b) #1 {
  %r = mul <2 x i64> %a, %b
  ret <2 x i64> %r
}

define <4 x i64> @rotl4(<4 x i64> %a) #0 {
  %r = call <4 x i64> @llvm.fshl.v4i64(<4 x i64> %a, <4 x i64> %a, <4 x i64> <i64 31, i64 31, i64 31, i64 31>)
  ret <4 x i64> %r
}

define <4 x i32> @rotr4x32(<4 x i32> %a) #0 {
  %r = call <4 x i32> @llvm.fshr.v4i32(<4 x i32> %a, <4 x i32> %a, <4 x i32> <i32 7, i32 7, i32 7, i32 7>)
  ret <4 x i32> %r
}

; Counts beyond the width are taken modulo it: 70 rotates by 6.
define <2 x i64> @rotl2_wide_count(<2 x i64> %a) #0 {
  %r = call <2 x i64> @llvm.fshl.v2i64(<2 x i64> %a, <2 x i64> %a, <2 x i64> <i64 70, i64 70>)
  ret <2 x i64> %r
}

define <4 x i64> @rotl4_lanes(<4 x i64> %a) #0 {
  %r = call <4 x i64> @llvm.fshl.v4i64(<4 x i64> %a, <4 x i64> %a, <4 x i64> <i64 1, i64 7, i64 12, i64 18>)
  ret <4 x i64> %r
}

define <4 x i32> @rotr4x32_variable(<4 x i32> %a, <4 x i32> %n) #0 {
  %r = call <4 x i32> @llvm.fshr.v4i32(<4 x i32> %a, <4 x i32> %a, <4 x i32> %n)
  ret <4 x i32> %r
}

; Without AVX-512: two shifts and an or, for a rotate and a funnel of two
; inputs alike.
define <2 x i64> @rotl2_sse(<2 x i64> %a) #2 {
  %r = call <2 x i64> @llvm.fshl.v2i64(<2 x i64> %a, <2 x i64> %a, <2 x i64> <i64 13, i64 13>)
  ret <2 x i64> %r
}

define <2 x i64> @funnel2_sse(<2 x i64> %a, <2 x i64> %b) #2 {
  %r = call <2 x i64> @llvm.fshl.v2i64(<2 x i64> %a, <2 x i64> %b, <2 x i64> <i64 13, i64 13>)
  ret <2 x i64> %r
}

define <8 x i16> @funnel8x16_sse(<8 x i16> %a, <8 x i16> %b) #2 {
  %r = call <8 x i16> @llvm.fshr.v8i16(<8 x i16> %a, <8 x i16> %b, <8 x i16> <i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3, i16 3>)
  ret <8 x i16> %r
}

; A count of zero leaves the first input of fshl, the second of fshr.
define <4 x i32> @funnel4x32_zero(<4 x i32> %a, <4 x i32> %b) #2 {
  %r = call <4 x i32> @llvm.fshr.v4i32(<4 x i32> %a, <4 x i32> %b, <4 x i32> <i32 32, i32 32, i32 32, i32 32>)
  ret <4 x i32> %r
}

; A funnel of two inputs by lane counts without AVX-512 stays lane by lane.
define <2 x i64> @funnel2_variable_sse(<2 x i64> %a, <2 x i64> %b, <2 x i64> %n) #2 {
  %r = call <2 x i64> @llvm.fshl.v2i64(<2 x i64> %a, <2 x i64> %b, <2 x i64> %n)
  ret <2 x i64> %r
}

; An EVEX result in a YMM register dirties its upper half: vzeroupper before
; the call. A YMM result returned keeps it (multiply4, rotl4).
define void @rotl4_then_call(ptr %p, <4 x i64> %a) #0 {
  %r = call <4 x i64> @llvm.fshl.v4i64(<4 x i64> %a, <4 x i64> %a, <4 x i64> <i64 9, i64 9, i64 9, i64 9>)
  store <4 x i64> %r, ptr %p
  call void @external()
  ret void
}

declare void @external()
declare <2 x i64> @llvm.fshl.v2i64(<2 x i64>, <2 x i64>, <2 x i64>)
declare <4 x i64> @llvm.fshl.v4i64(<4 x i64>, <4 x i64>, <4 x i64>)
declare <4 x i32> @llvm.fshr.v4i32(<4 x i32>, <4 x i32>, <4 x i32>)
declare <8 x i16> @llvm.fshr.v8i16(<8 x i16>, <8 x i16>, <8 x i16>)

attributes #0 = { "target-features"="+avx2,+avx512f,+avx512vl,+avx512dq" "min-legal-vector-width"="256" }
attributes #1 = { "target-features"="+avx2" "min-legal-vector-width"="256" }
attributes #2 = { "target-features"="+sse2" }
