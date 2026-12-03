; Read-modify-writes that x86 has no instruction for, which become
; loops of compare-exchanges before selection (isel/atomic_expand.py):
; and/or/xor whose old value is read, nand, the minimums and maximums,
; the wrapping and conditional subtractions at every width, and the
; floating-point operations; a floating-point xchg is that of the bits.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i8 @and_i8(ptr %p, i8 %v) {
  %old = atomicrmw and ptr %p, i8 %v seq_cst
  ret i8 %old
}

define i16 @and_i16(ptr %p, i16 %v) {
  %old = atomicrmw and ptr %p, i16 %v seq_cst
  ret i16 %old
}

define i32 @and_i32(ptr %p, i32 %v) {
  %old = atomicrmw and ptr %p, i32 %v seq_cst
  ret i32 %old
}

define i64 @and_i64(ptr %p, i64 %v) {
  %old = atomicrmw and ptr %p, i64 %v seq_cst
  ret i64 %old
}

define i8 @or_i8(ptr %p, i8 %v) {
  %old = atomicrmw or ptr %p, i8 %v acquire
  ret i8 %old
}

define i16 @or_i16(ptr %p, i16 %v) {
  %old = atomicrmw or ptr %p, i16 %v acquire
  ret i16 %old
}

define i32 @or_i32(ptr %p, i32 %v) {
  %old = atomicrmw or ptr %p, i32 %v acquire
  ret i32 %old
}

define i64 @or_i64(ptr %p, i64 %v) {
  %old = atomicrmw or ptr %p, i64 %v acquire
  ret i64 %old
}

define i8 @xor_i8(ptr %p, i8 %v) {
  %old = atomicrmw xor ptr %p, i8 %v release
  ret i8 %old
}

define i16 @xor_i16(ptr %p, i16 %v) {
  %old = atomicrmw xor ptr %p, i16 %v release
  ret i16 %old
}

define i32 @xor_i32(ptr %p, i32 %v) {
  %old = atomicrmw xor ptr %p, i32 %v release
  ret i32 %old
}

define i64 @xor_i64(ptr %p, i64 %v) {
  %old = atomicrmw xor ptr %p, i64 %v release
  ret i64 %old
}

define i8 @nand_i8(ptr %p, i8 %v) {
  %old = atomicrmw nand ptr %p, i8 %v acq_rel
  ret i8 %old
}

define i16 @nand_i16(ptr %p, i16 %v) {
  %old = atomicrmw nand ptr %p, i16 %v acq_rel
  ret i16 %old
}

define i32 @nand_i32(ptr %p, i32 %v) {
  %old = atomicrmw nand ptr %p, i32 %v acq_rel
  ret i32 %old
}

define i64 @nand_i64(ptr %p, i64 %v) {
  %old = atomicrmw nand ptr %p, i64 %v acq_rel
  ret i64 %old
}

define i8 @max_i8(ptr %p, i8 %v) {
  %old = atomicrmw max ptr %p, i8 %v monotonic
  ret i8 %old
}

define i16 @max_i16(ptr %p, i16 %v) {
  %old = atomicrmw max ptr %p, i16 %v monotonic
  ret i16 %old
}

define i32 @max_i32(ptr %p, i32 %v) {
  %old = atomicrmw max ptr %p, i32 %v monotonic
  ret i32 %old
}

define i64 @max_i64(ptr %p, i64 %v) {
  %old = atomicrmw max ptr %p, i64 %v monotonic
  ret i64 %old
}

define i8 @min_i8(ptr %p, i8 %v) {
  %old = atomicrmw min ptr %p, i8 %v seq_cst
  ret i8 %old
}

define i16 @min_i16(ptr %p, i16 %v) {
  %old = atomicrmw min ptr %p, i16 %v seq_cst
  ret i16 %old
}

define i32 @min_i32(ptr %p, i32 %v) {
  %old = atomicrmw min ptr %p, i32 %v seq_cst
  ret i32 %old
}

define i64 @min_i64(ptr %p, i64 %v) {
  %old = atomicrmw min ptr %p, i64 %v seq_cst
  ret i64 %old
}

define i8 @umax_i8(ptr %p, i8 %v) {
  %old = atomicrmw umax ptr %p, i8 %v acquire
  ret i8 %old
}

define i16 @umax_i16(ptr %p, i16 %v) {
  %old = atomicrmw umax ptr %p, i16 %v acquire
  ret i16 %old
}

define i32 @umax_i32(ptr %p, i32 %v) {
  %old = atomicrmw umax ptr %p, i32 %v acquire
  ret i32 %old
}

define i64 @umax_i64(ptr %p, i64 %v) {
  %old = atomicrmw umax ptr %p, i64 %v acquire
  ret i64 %old
}

define i8 @umin_i8(ptr %p, i8 %v) {
  %old = atomicrmw umin ptr %p, i8 %v release
  ret i8 %old
}

define i16 @umin_i16(ptr %p, i16 %v) {
  %old = atomicrmw umin ptr %p, i16 %v release
  ret i16 %old
}

define i32 @umin_i32(ptr %p, i32 %v) {
  %old = atomicrmw umin ptr %p, i32 %v release
  ret i32 %old
}

define i64 @umin_i64(ptr %p, i64 %v) {
  %old = atomicrmw umin ptr %p, i64 %v release
  ret i64 %old
}

define i8 @uinc_wrap_i8(ptr %p, i8 %v) {
  %old = atomicrmw uinc_wrap ptr %p, i8 %v seq_cst
  ret i8 %old
}

define i16 @uinc_wrap_i16(ptr %p, i16 %v) {
  %old = atomicrmw uinc_wrap ptr %p, i16 %v seq_cst
  ret i16 %old
}

define i32 @uinc_wrap_i32(ptr %p, i32 %v) {
  %old = atomicrmw uinc_wrap ptr %p, i32 %v seq_cst
  ret i32 %old
}

define i64 @uinc_wrap_i64(ptr %p, i64 %v) {
  %old = atomicrmw uinc_wrap ptr %p, i64 %v seq_cst
  ret i64 %old
}

define i8 @udec_wrap_i8(ptr %p, i8 %v) {
  %old = atomicrmw udec_wrap ptr %p, i8 %v acq_rel
  ret i8 %old
}

define i16 @udec_wrap_i16(ptr %p, i16 %v) {
  %old = atomicrmw udec_wrap ptr %p, i16 %v acq_rel
  ret i16 %old
}

define i32 @udec_wrap_i32(ptr %p, i32 %v) {
  %old = atomicrmw udec_wrap ptr %p, i32 %v acq_rel
  ret i32 %old
}

define i64 @udec_wrap_i64(ptr %p, i64 %v) {
  %old = atomicrmw udec_wrap ptr %p, i64 %v acq_rel
  ret i64 %old
}

define i8 @usub_cond_i8(ptr %p, i8 %v) {
  %old = atomicrmw usub_cond ptr %p, i8 %v monotonic
  ret i8 %old
}

define i16 @usub_cond_i16(ptr %p, i16 %v) {
  %old = atomicrmw usub_cond ptr %p, i16 %v monotonic
  ret i16 %old
}

define i32 @usub_cond_i32(ptr %p, i32 %v) {
  %old = atomicrmw usub_cond ptr %p, i32 %v monotonic
  ret i32 %old
}

define i64 @usub_cond_i64(ptr %p, i64 %v) {
  %old = atomicrmw usub_cond ptr %p, i64 %v monotonic
  ret i64 %old
}

define i8 @usub_sat_i8(ptr %p, i8 %v) {
  %old = atomicrmw usub_sat ptr %p, i8 %v seq_cst
  ret i8 %old
}

define i16 @usub_sat_i16(ptr %p, i16 %v) {
  %old = atomicrmw usub_sat ptr %p, i16 %v seq_cst
  ret i16 %old
}

define i32 @usub_sat_i32(ptr %p, i32 %v) {
  %old = atomicrmw usub_sat ptr %p, i32 %v seq_cst
  ret i32 %old
}

define i64 @usub_sat_i64(ptr %p, i64 %v) {
  %old = atomicrmw usub_sat ptr %p, i64 %v seq_cst
  ret i64 %old
}

define float @fadd_float(ptr %p, float %v) {
  %old = atomicrmw fadd ptr %p, float %v seq_cst
  ret float %old
}

define double @fadd_double(ptr %p, double %v) {
  %old = atomicrmw fadd ptr %p, double %v seq_cst
  ret double %old
}

define float @fsub_float(ptr %p, float %v) {
  %old = atomicrmw fsub ptr %p, float %v seq_cst
  ret float %old
}

define double @fsub_double(ptr %p, double %v) {
  %old = atomicrmw fsub ptr %p, double %v seq_cst
  ret double %old
}

define float @fmax_float(ptr %p, float %v) {
  %old = atomicrmw fmax ptr %p, float %v seq_cst
  ret float %old
}

define double @fmax_double(ptr %p, double %v) {
  %old = atomicrmw fmax ptr %p, double %v seq_cst
  ret double %old
}

define float @fmin_float(ptr %p, float %v) {
  %old = atomicrmw fmin ptr %p, float %v seq_cst
  ret float %old
}

define double @fmin_double(ptr %p, double %v) {
  %old = atomicrmw fmin ptr %p, double %v seq_cst
  ret double %old
}

define float @fmaximum_float(ptr %p, float %v) {
  %old = atomicrmw fmaximum ptr %p, float %v seq_cst
  ret float %old
}

define double @fmaximum_double(ptr %p, double %v) {
  %old = atomicrmw fmaximum ptr %p, double %v seq_cst
  ret double %old
}

define float @fminimum_float(ptr %p, float %v) {
  %old = atomicrmw fminimum ptr %p, float %v seq_cst
  ret float %old
}

define double @fminimum_double(ptr %p, double %v) {
  %old = atomicrmw fminimum ptr %p, double %v seq_cst
  ret double %old
}

define float @fmaximumnum_float(ptr %p, float %v) {
  %old = atomicrmw fmaximumnum ptr %p, float %v seq_cst
  ret float %old
}

define double @fmaximumnum_double(ptr %p, double %v) {
  %old = atomicrmw fmaximumnum ptr %p, double %v seq_cst
  ret double %old
}

define float @fminimumnum_float(ptr %p, float %v) {
  %old = atomicrmw fminimumnum ptr %p, float %v seq_cst
  ret float %old
}

define double @fminimumnum_double(ptr %p, double %v) {
  %old = atomicrmw fminimumnum ptr %p, double %v seq_cst
  ret double %old
}

define float @xchg_float(ptr %p, float %v) {
  %old = atomicrmw xchg ptr %p, float %v seq_cst
  ret float %old
}

define double @xchg_double(ptr %p, double %v) {
  %old = atomicrmw xchg ptr %p, double %v seq_cst
  ret double %old
}

; nand needs the loop even where its old value is unread.
define void @nand_unread(ptr %p, i32 %v) {
  %old = atomicrmw nand ptr %p, i32 %v seq_cst
  ret void
}

; A bit set and tested: `lock bts` (atomic_bit_tests.ll).
define i1 @set_bit(ptr %p) {
  %old = atomicrmw or ptr %p, i32 4 seq_cst
  %bit = and i32 %old, 4
  %was = icmp ne i32 %bit, 0
  ret i1 %was
}

; A constant operand, and the old value read in a later block.
define i64 @max_constant_branch(ptr %p) {
entry:
  %old = atomicrmw max ptr %p, i64 100 seq_cst
  %raised = icmp slt i64 %old, 100
  br i1 %raised, label %yes, label %no
yes:
  ret i64 1
no:
  %twice = shl i64 %old, 1
  ret i64 %twice
}

; In a loop, what follows the exchange in its block after the expansion's.
define i16 @xor_each(ptr %p, ptr %values, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %sum = phi i16 [ 0, %entry ], [ %sum_next, %loop ]
  %slot = getelementptr i16, ptr %values, i64 %i
  %v = load i16, ptr %slot
  %old = atomicrmw xor ptr %p, i16 %v monotonic
  %sum_next = add i16 %sum, %old
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret i16 %sum_next
}

; Volatile, and on a local slot.
define i8 @volatile_and(ptr %p, i8 %v) {
  %old = atomicrmw volatile and ptr %p, i8 %v acquire
  ret i8 %old
}

define i32 @local_umin(i32 %a, i32 %b) {
  %slot = alloca i32, align 4
  store i32 %a, ptr %slot
  %old = atomicrmw umin ptr %slot, i32 %b seq_cst
  %now = load i32, ptr %slot
  %sum = add i32 %old, %now
  ret i32 %sum
}
