; Floating-point values that are only bits on their way
; (isel/float_bits.py): a select of two constants on an integer condition
; as an integer select of immediates, floating-point constants stored as
; integer immediates where one store of an immediate writes them, and stores
; of a bitcast's source.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; A flag per element, stored as 1.0 or 0.0.
define void @flags(ptr %d, ptr %k, i32 %key, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %pk = getelementptr inbounds i32, ptr %k, i64 %i
  %kv = load i32, ptr %pk, align 4
  %c = icmp eq i32 %kv, %key
  %v = select i1 %c, double 1.0, double 0.0
  %pd = getelementptr inbounds double, ptr %d, i64 %i
  store double %v, ptr %pd, align 8
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define void @flags_float(ptr %d, i32 %a, i32 %b) {
  %c = icmp slt i32 %a, %b
  %v = select i1 %c, float -2.5, float 4.0
  store float %v, ptr %d, align 4
  ret void
}

; The select's value is computed with: it stays a floating-point select,
; whose integer CMOV in selection takes the constants as immediates.
define double @scaled(i1 %c, double %x) {
  %v = select i1 %c, double 2.5, double -1.0
  %r = fmul double %v, %x
  ret double %r
}

define void @store_float(ptr %p) {
  store float 1.0, ptr %p, align 4
  ret void
}

define void @store_zeros(ptr %p) {
  store double 0.0, ptr %p, align 8
  %f = getelementptr inbounds i8, ptr %p, i64 8
  store float 0.0, ptr %f, align 4
  ; -0.0's bits need a register, and it stays a pool load.
  %n = getelementptr inbounds i8, ptr %p, i64 16
  store double -0.0, ptr %n, align 8
  ret void
}

define void @store_bitcast(ptr %p, i64 %v) {
  %d = bitcast i64 %v to double
  store double %d, ptr %p, align 8
  ret void
}

; These stay floating-point.

; 1.0's bits need a register: as a general register, no shorter than the
; pool load into XMM.
define void @store_double(ptr %p) {
  store double 1.0, ptr %p, align 8
  ret void
}

; One arm computed: as a branch, its computation can stay on its path.
define double @one_constant(i1 %c, double %x) {
  %y = fmul double %x, %x
  %v = select i1 %c, double %y, double 1.0
  ret double %v
}

; A select on a floating-point comparison stays in XMM registers.
define void @compared(ptr %d, double %a, double %b) {
  %c = fcmp olt double %a, %b
  %v = select i1 %c, double 1.0, double 0.0
  store double %v, ptr %d, align 8
  ret void
}

define void @store_volatile(ptr %p) {
  store volatile double 1.0, ptr %p, align 8
  ret void
}
