; vzeroupper around YMM results of EVEX instructions, whose class is that
; of all 32 YMM registers: none in front of a return that hands one back,
; one in front of a call after one was written. vzeroupper_evex_asm.mi holds
; the assembly.
target triple = "x86_64-unknown-linux-gnu"

; AVX-512VL's vpsravq: the result goes back in YMM0 with its upper half.
define <4 x i64> @shift_returned(<4 x i64> %a, <4 x i64> %b) #0 {
  %r = ashr <4 x i64> %a, %b
  ret <4 x i64> %r
}

define void @shift_then_call(ptr %p, <4 x i64> %a, <4 x i64> %b) #0 {
  %r = ashr <4 x i64> %a, %b
  store <4 x i64> %r, ptr %p
  call void @external()
  ret void
}

declare void @external()

attributes #0 = { "target-features"="+avx2,+avx512f,+avx512vl" "min-legal-vector-width"="256" }
