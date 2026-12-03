; atomicrmw of half and bfloat: compare-exchange loops on the 16 bits,
; computed in float (isel/half_bits.py), and xchg of the bits. The
; operand comes in as bits: half and bfloat arguments are not supported.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i16 @fadd_half(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to half
  %old = atomicrmw fadd ptr %p, half %v seq_cst
  %r = bitcast half %old to i16
  ret i16 %r
}

define i16 @fsub_half(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to half
  %old = atomicrmw fsub ptr %p, half %v acquire
  %r = bitcast half %old to i16
  ret i16 %r
}

define i16 @fmax_half(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to half
  %old = atomicrmw fmax ptr %p, half %v release
  %r = bitcast half %old to i16
  ret i16 %r
}

define i16 @fmin_half(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to half
  %old = atomicrmw fmin ptr %p, half %v acq_rel
  %r = bitcast half %old to i16
  ret i16 %r
}

define i16 @fmaximum_half(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to half
  %old = atomicrmw fmaximum ptr %p, half %v monotonic
  %r = bitcast half %old to i16
  ret i16 %r
}

define i16 @fminimum_half(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to half
  %old = atomicrmw fminimum ptr %p, half %v seq_cst
  %r = bitcast half %old to i16
  ret i16 %r
}

define i16 @fmaximumnum_half(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to half
  %old = atomicrmw fmaximumnum ptr %p, half %v acquire
  %r = bitcast half %old to i16
  ret i16 %r
}

define i16 @fminimumnum_half(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to half
  %old = atomicrmw fminimumnum ptr %p, half %v release
  %r = bitcast half %old to i16
  ret i16 %r
}

define i16 @xchg_half(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to half
  %old = atomicrmw xchg ptr %p, half %v acq_rel
  %r = bitcast half %old to i16
  ret i16 %r
}

define i16 @fadd_bfloat(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to bfloat
  %old = atomicrmw fadd ptr %p, bfloat %v seq_cst
  %r = bitcast bfloat %old to i16
  ret i16 %r
}

define i16 @fsub_bfloat(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to bfloat
  %old = atomicrmw fsub ptr %p, bfloat %v acquire
  %r = bitcast bfloat %old to i16
  ret i16 %r
}

define i16 @fmax_bfloat(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to bfloat
  %old = atomicrmw fmax ptr %p, bfloat %v release
  %r = bitcast bfloat %old to i16
  ret i16 %r
}

define i16 @fmin_bfloat(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to bfloat
  %old = atomicrmw fmin ptr %p, bfloat %v acq_rel
  %r = bitcast bfloat %old to i16
  ret i16 %r
}

define i16 @fmaximum_bfloat(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to bfloat
  %old = atomicrmw fmaximum ptr %p, bfloat %v monotonic
  %r = bitcast bfloat %old to i16
  ret i16 %r
}

define i16 @fminimum_bfloat(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to bfloat
  %old = atomicrmw fminimum ptr %p, bfloat %v seq_cst
  %r = bitcast bfloat %old to i16
  ret i16 %r
}

define i16 @fmaximumnum_bfloat(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to bfloat
  %old = atomicrmw fmaximumnum ptr %p, bfloat %v acquire
  %r = bitcast bfloat %old to i16
  ret i16 %r
}

define i16 @fminimumnum_bfloat(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to bfloat
  %old = atomicrmw fminimumnum ptr %p, bfloat %v release
  %r = bitcast bfloat %old to i16
  ret i16 %r
}

define i16 @xchg_bfloat(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to bfloat
  %old = atomicrmw xchg ptr %p, bfloat %v acq_rel
  %r = bitcast bfloat %old to i16
  ret i16 %r
}

; A constant operand, converted when the loop is built.
define i16 @fsub_one_half(ptr %p) {
  %old = atomicrmw fsub ptr %p, half 1.0 monotonic
  %r = bitcast half %old to i16
  ret i16 %r
}

; The old value unread.
define void @fmaximum_unread_bfloat(ptr %p, i16 %bits) {
  %v = bitcast i16 %bits to bfloat
  %old = atomicrmw fmaximum ptr %p, bfloat %v seq_cst
  ret void
}
