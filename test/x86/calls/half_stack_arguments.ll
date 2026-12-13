; `half` and `bfloat` arguments past the eighth go on the stack: the caller
; stores them from an XMM register, the callee loads them into one.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define half @half_ninth(half %a0, half %a1, half %a2, half %a3, half %a4, half %a5, half %a6, half %a7, half %a8, half %a9) noinline {
  ret half %a8
}

define i16 @half_tenth_bits(half %a0, half %a1, half %a2, half %a3, half %a4, half %a5, half %a6, half %a7, half %a8, half %a9) noinline {
  %bits = bitcast half %a9 to i16
  ret i16 %bits
}

; Swaps the two on the stack.
define half @half_pass(half %a0, half %a1, half %a2, half %a3, half %a4, half %a5, half %a6, half %a7, half %a8, half %a9) {
  %r = call half @half_ninth(half %a0, half %a1, half %a2, half %a3, half %a4, half %a5, half %a6, half %a7, half %a9, half %a8)
  ret half %r
}

define bfloat @bfloat_ninth(bfloat %a0, bfloat %a1, bfloat %a2, bfloat %a3, bfloat %a4, bfloat %a5, bfloat %a6, bfloat %a7, bfloat %a8, bfloat %a9) noinline {
  ret bfloat %a8
}

define i16 @bfloat_tenth_bits(bfloat %a0, bfloat %a1, bfloat %a2, bfloat %a3, bfloat %a4, bfloat %a5, bfloat %a6, bfloat %a7, bfloat %a8, bfloat %a9) noinline {
  %bits = bitcast bfloat %a9 to i16
  ret i16 %bits
}

; Swaps the two on the stack.
define bfloat @bfloat_pass(bfloat %a0, bfloat %a1, bfloat %a2, bfloat %a3, bfloat %a4, bfloat %a5, bfloat %a6, bfloat %a7, bfloat %a8, bfloat %a9) {
  %r = call bfloat @bfloat_ninth(bfloat %a0, bfloat %a1, bfloat %a2, bfloat %a3, bfloat %a4, bfloat %a5, bfloat %a6, bfloat %a7, bfloat %a9, bfloat %a8)
  ret bfloat %r
}
