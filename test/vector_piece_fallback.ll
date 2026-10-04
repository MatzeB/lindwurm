; A wide value reaching an operation that splitting into 128-bit pieces
; cannot rewrite: the graph takes the scalar fallback instead. From mafft,
; which converts <4 x double> loads to <4 x float> with fptrunc; the result
; is 128 bits wide and legal, but the loads split into two pieces.
; vector_piece_fallback_check.ll runs it.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @narrow(ptr %in, ptr %out) {
  %x = load <4 x double>, ptr %in, align 8
  %y = fptrunc <4 x double> %x to <4 x float>
  store <4 x float> %y, ptr %out, align 4
  ret void
}

define void @widen(ptr %in, ptr %out) {
  %x = load <4 x float>, ptr %in, align 4
  %y = fpext <4 x float> %x to <4 x double>
  store <4 x double> %y, ptr %out, align 8
  ret void
}
