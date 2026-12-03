; Atomic add/sub/and/or/xor whose result is only compared, which the
; flags of the LOCK form decide (x86/isel/atomic_rewrites.py).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; The new value of add, compared with 0.
define i1 @add_new_eq_i8(ptr %p, i8 %v) {
  %old = atomicrmw add ptr %p, i8 %v seq_cst
  %new = add i8 %old, %v
  %c = icmp eq i8 %new, 0
  ret i1 %c
}

; The new value of add, compared with 0.
define i1 @add_new_ne_i16(ptr %p, i16 %v) {
  %old = atomicrmw add ptr %p, i16 %v acq_rel
  %new = add i16 %v, %old
  %c = icmp ne i16 %new, 0
  ret i1 %c
}

; The new value of add, compared with 0.
define i1 @add_new_slt_i32(ptr %p, i32 %v) {
  %old = atomicrmw add ptr %p, i32 %v monotonic
  %new = add i32 %old, %v
  %c = icmp slt i32 %new, 0
  ret i1 %c
}

; The new value of add, compared with -1.
define i1 @add_new_sgt_i64(ptr %p, i64 %v) {
  %old = atomicrmw add ptr %p, i64 %v release
  %new = add i64 %v, %old
  %c = icmp sgt i64 %new, -1
  ret i1 %c
}

; The new value of add, compared with 0.
define i1 @add_new_sge_i8(ptr %p, i8 %v) {
  %old = atomicrmw add ptr %p, i8 %v seq_cst
  %new = add i8 %old, %v
  %c = icmp sge i8 %new, 0
  ret i1 %c
}

; The new value of add, compared with -1.
define i1 @add_new_sle_i16(ptr %p, i16 %v) {
  %old = atomicrmw add ptr %p, i16 %v acq_rel
  %new = add i16 %v, %old
  %c = icmp sle i16 %new, -1
  ret i1 %c
}

; The new value of sub, compared with 0.
define i1 @sub_new_eq_i16(ptr %p, i16 %v) {
  %old = atomicrmw sub ptr %p, i16 %v seq_cst
  %new = sub i16 %old, %v
  %c = icmp eq i16 %new, 0
  ret i1 %c
}

; The new value of sub, compared with 0.
define i1 @sub_new_ne_i32(ptr %p, i32 %v) {
  %old = atomicrmw sub ptr %p, i32 %v acq_rel
  %new = sub i32 %old, %v
  %c = icmp ne i32 %new, 0
  ret i1 %c
}

; The new value of sub, compared with 0.
define i1 @sub_new_slt_i64(ptr %p, i64 %v) {
  %old = atomicrmw sub ptr %p, i64 %v monotonic
  %new = sub i64 %old, %v
  %c = icmp slt i64 %new, 0
  ret i1 %c
}

; The new value of sub, compared with -1.
define i1 @sub_new_sgt_i8(ptr %p, i8 %v) {
  %old = atomicrmw sub ptr %p, i8 %v release
  %new = sub i8 %old, %v
  %c = icmp sgt i8 %new, -1
  ret i1 %c
}

; The new value of sub, compared with 0.
define i1 @sub_new_sge_i16(ptr %p, i16 %v) {
  %old = atomicrmw sub ptr %p, i16 %v seq_cst
  %new = sub i16 %old, %v
  %c = icmp sge i16 %new, 0
  ret i1 %c
}

; The new value of sub, compared with -1.
define i1 @sub_new_sle_i32(ptr %p, i32 %v) {
  %old = atomicrmw sub ptr %p, i32 %v acq_rel
  %new = sub i32 %old, %v
  %c = icmp sle i32 %new, -1
  ret i1 %c
}

; The new value of and, compared with 0.
define i1 @and_new_eq_i32(ptr %p, i32 %v) {
  %old = atomicrmw and ptr %p, i32 %v seq_cst
  %new = and i32 %old, %v
  %c = icmp eq i32 %new, 0
  ret i1 %c
}

; The new value of and, compared with 0.
define i1 @and_new_ne_i64(ptr %p, i64 %v) {
  %old = atomicrmw and ptr %p, i64 %v acq_rel
  %new = and i64 %v, %old
  %c = icmp ne i64 %new, 0
  ret i1 %c
}

; The new value of and, compared with 0.
define i1 @and_new_slt_i8(ptr %p, i8 %v) {
  %old = atomicrmw and ptr %p, i8 %v monotonic
  %new = and i8 %old, %v
  %c = icmp slt i8 %new, 0
  ret i1 %c
}

; The new value of and, compared with -1.
define i1 @and_new_sgt_i16(ptr %p, i16 %v) {
  %old = atomicrmw and ptr %p, i16 %v release
  %new = and i16 %v, %old
  %c = icmp sgt i16 %new, -1
  ret i1 %c
}

; The new value of and, compared with 0.
define i1 @and_new_sge_i32(ptr %p, i32 %v) {
  %old = atomicrmw and ptr %p, i32 %v seq_cst
  %new = and i32 %old, %v
  %c = icmp sge i32 %new, 0
  ret i1 %c
}

; The new value of and, compared with -1.
define i1 @and_new_sle_i64(ptr %p, i64 %v) {
  %old = atomicrmw and ptr %p, i64 %v acq_rel
  %new = and i64 %v, %old
  %c = icmp sle i64 %new, -1
  ret i1 %c
}

; The new value of or, compared with 0.
define i1 @or_new_eq_i64(ptr %p, i64 %v) {
  %old = atomicrmw or ptr %p, i64 %v seq_cst
  %new = or i64 %old, %v
  %c = icmp eq i64 %new, 0
  ret i1 %c
}

; The new value of or, compared with 0.
define i1 @or_new_ne_i8(ptr %p, i8 %v) {
  %old = atomicrmw or ptr %p, i8 %v acq_rel
  %new = or i8 %v, %old
  %c = icmp ne i8 %new, 0
  ret i1 %c
}

; The new value of or, compared with 0.
define i1 @or_new_slt_i16(ptr %p, i16 %v) {
  %old = atomicrmw or ptr %p, i16 %v monotonic
  %new = or i16 %old, %v
  %c = icmp slt i16 %new, 0
  ret i1 %c
}

; The new value of or, compared with -1.
define i1 @or_new_sgt_i32(ptr %p, i32 %v) {
  %old = atomicrmw or ptr %p, i32 %v release
  %new = or i32 %v, %old
  %c = icmp sgt i32 %new, -1
  ret i1 %c
}

; The new value of or, compared with 0.
define i1 @or_new_sge_i64(ptr %p, i64 %v) {
  %old = atomicrmw or ptr %p, i64 %v seq_cst
  %new = or i64 %old, %v
  %c = icmp sge i64 %new, 0
  ret i1 %c
}

; The new value of or, compared with -1.
define i1 @or_new_sle_i8(ptr %p, i8 %v) {
  %old = atomicrmw or ptr %p, i8 %v acq_rel
  %new = or i8 %v, %old
  %c = icmp sle i8 %new, -1
  ret i1 %c
}

; The new value of xor, compared with 0.
define i1 @xor_new_eq_i8(ptr %p, i8 %v) {
  %old = atomicrmw xor ptr %p, i8 %v seq_cst
  %new = xor i8 %old, %v
  %c = icmp eq i8 %new, 0
  ret i1 %c
}

; The new value of xor, compared with 0.
define i1 @xor_new_ne_i16(ptr %p, i16 %v) {
  %old = atomicrmw xor ptr %p, i16 %v acq_rel
  %new = xor i16 %v, %old
  %c = icmp ne i16 %new, 0
  ret i1 %c
}

; The new value of xor, compared with 0.
define i1 @xor_new_slt_i32(ptr %p, i32 %v) {
  %old = atomicrmw xor ptr %p, i32 %v monotonic
  %new = xor i32 %old, %v
  %c = icmp slt i32 %new, 0
  ret i1 %c
}

; The new value of xor, compared with -1.
define i1 @xor_new_sgt_i64(ptr %p, i64 %v) {
  %old = atomicrmw xor ptr %p, i64 %v release
  %new = xor i64 %v, %old
  %c = icmp sgt i64 %new, -1
  ret i1 %c
}

; The new value of xor, compared with 0.
define i1 @xor_new_sge_i8(ptr %p, i8 %v) {
  %old = atomicrmw xor ptr %p, i8 %v seq_cst
  %new = xor i8 %old, %v
  %c = icmp sge i8 %new, 0
  ret i1 %c
}

; The new value of xor, compared with -1.
define i1 @xor_new_sle_i16(ptr %p, i16 %v) {
  %old = atomicrmw xor ptr %p, i16 %v acq_rel
  %new = xor i16 %v, %old
  %c = icmp sle i16 %new, -1
  ret i1 %c
}

; `old == v`: the new value of sub is zero.
define i1 @sub_old_eq_i16(ptr %p, i16 %v) {
  %old = atomicrmw sub ptr %p, i16 %v seq_cst
  %c = icmp eq i16 %old, %v
  ret i1 %c
}

; `v != old`: the new value of xor is not zero.
define i1 @xor_old_ne_i16(ptr %p, i16 %v) {
  %old = atomicrmw xor ptr %p, i16 %v seq_cst
  %c = icmp ne i16 %v, %old
  ret i1 %c
}

; `old == -v`: the new value of add is zero.
define i1 @add_old_neg_i16(ptr %p, i16 %v) {
  %neg = sub i16 0, %v
  %old = atomicrmw add ptr %p, i16 %v seq_cst
  %c = icmp eq i16 %old, %neg
  ret i1 %c
}

; `old == v`: the new value of sub is zero.
define i1 @sub_old_eq_i32(ptr %p, i32 %v) {
  %old = atomicrmw sub ptr %p, i32 %v seq_cst
  %c = icmp eq i32 %old, %v
  ret i1 %c
}

; `v != old`: the new value of xor is not zero.
define i1 @xor_old_ne_i32(ptr %p, i32 %v) {
  %old = atomicrmw xor ptr %p, i32 %v seq_cst
  %c = icmp ne i32 %v, %old
  ret i1 %c
}

; `old == -v`: the new value of add is zero.
define i1 @add_old_neg_i32(ptr %p, i32 %v) {
  %neg = sub i32 0, %v
  %old = atomicrmw add ptr %p, i32 %v seq_cst
  %c = icmp eq i32 %old, %neg
  ret i1 %c
}

; `old == v`: the new value of sub is zero.
define i1 @sub_old_eq_i64(ptr %p, i64 %v) {
  %old = atomicrmw sub ptr %p, i64 %v seq_cst
  %c = icmp eq i64 %old, %v
  ret i1 %c
}

; `v != old`: the new value of xor is not zero.
define i1 @xor_old_ne_i64(ptr %p, i64 %v) {
  %old = atomicrmw xor ptr %p, i64 %v seq_cst
  %c = icmp ne i64 %v, %old
  ret i1 %c
}

; `old == -v`: the new value of add is zero.
define i1 @add_old_neg_i64(ptr %p, i64 %v) {
  %neg = sub i64 0, %v
  %old = atomicrmw add ptr %p, i64 %v seq_cst
  %c = icmp eq i64 %old, %neg
  ret i1 %c
}

; `old ult v` is the flags of `cmp old, v`, those of sub.
define i1 @sub_old_ult_i32(ptr %p, i32 %v) {
  %old = atomicrmw sub ptr %p, i32 %v seq_cst
  %c = icmp ult i32 %old, %v
  ret i1 %c
}

; `old ugt v` is the flags of `cmp old, v`, those of sub.
define i1 @sub_old_ugt_i32(ptr %p, i32 %v) {
  %old = atomicrmw sub ptr %p, i32 %v seq_cst
  %c = icmp ugt i32 %old, %v
  ret i1 %c
}

; `old ule v` is the flags of `cmp old, v`, those of sub.
define i1 @sub_old_ule_i32(ptr %p, i32 %v) {
  %old = atomicrmw sub ptr %p, i32 %v seq_cst
  %c = icmp ule i32 %old, %v
  ret i1 %c
}

; `old uge v` is the flags of `cmp old, v`, those of sub.
define i1 @sub_old_uge_i32(ptr %p, i32 %v) {
  %old = atomicrmw sub ptr %p, i32 %v seq_cst
  %c = icmp uge i32 %old, %v
  ret i1 %c
}

; `old slt v` is the flags of `cmp old, v`, those of sub.
define i1 @sub_old_slt_i32(ptr %p, i32 %v) {
  %old = atomicrmw sub ptr %p, i32 %v seq_cst
  %c = icmp slt i32 %old, %v
  ret i1 %c
}

; `old sgt v` is the flags of `cmp old, v`, those of sub.
define i1 @sub_old_sgt_i32(ptr %p, i32 %v) {
  %old = atomicrmw sub ptr %p, i32 %v seq_cst
  %c = icmp sgt i32 %old, %v
  ret i1 %c
}

; `old sle v` is the flags of `cmp old, v`, those of sub.
define i1 @sub_old_sle_i32(ptr %p, i32 %v) {
  %old = atomicrmw sub ptr %p, i32 %v seq_cst
  %c = icmp sle i32 %old, %v
  ret i1 %c
}

; `old sge v` is the flags of `cmp old, v`, those of sub.
define i1 @sub_old_sge_i32(ptr %p, i32 %v) {
  %old = atomicrmw sub ptr %p, i32 %v seq_cst
  %c = icmp sge i32 %old, %v
  ret i1 %c
}

; A reference count dropped to zero: lock dec, sete.
define i1 @sub_one_last_i64(ptr %p) {
  %old = atomicrmw sub ptr %p, i64 1 acq_rel
  %c = icmp eq i64 %old, 1
  ret i1 %c
}

; An add of -1 tested for zero: lock dec.
define i1 @add_minus_one_i16(ptr %p) {
  %old = atomicrmw add ptr %p, i16 -1 seq_cst
  %new = add i16 %old, -1
  %c = icmp eq i16 %new, 0
  ret i1 %c
}

; An add of 1 tested for its sign: lock inc, sets.
define i1 @add_one_sign_i8(ptr %p) {
  %old = atomicrmw add ptr %p, i8 1 seq_cst
  %new = add i8 %old, 1
  %c = icmp slt i8 %new, 0
  ret i1 %c
}

; A sub of 1 tested for its borrow keeps lock sub: DEC leaves CF alone.
define i1 @sub_one_below_i32(ptr %p) {
  %old = atomicrmw sub ptr %p, i32 1 seq_cst
  %c = icmp ult i32 %old, 1
  ret i1 %c
}

; An immediate operand: lock and $imm.
define i1 @and_constant_i32(ptr %p) {
  %old = atomicrmw and ptr %p, i32 255 seq_cst
  %new = and i32 %old, 255
  %c = icmp ne i32 %new, 0
  ret i1 %c
}

; A test and its negation share one locked or.
define i32 @or_both_i32(ptr %p, i32 %v) {
  %old = atomicrmw or ptr %p, i32 %v seq_cst
  %new = or i32 %old, %v
  %z = icmp eq i32 %new, 0
  %nz = icmp ne i32 %new, 0
  %a = zext i1 %z to i32
  %b = zext i1 %nz to i32
  %b2 = shl i32 %b, 1
  %r = or i32 %a, %b2
  ret i32 %r
}

; A branch on the sign of the sum.
define i32 @add_branch_i64(ptr %p, i64 %v) {
  %old = atomicrmw add ptr %p, i64 %v seq_cst
  %new = add i64 %old, %v
  %neg = icmp slt i64 %new, 0
  br i1 %neg, label %negative, label %positive
negative:
  ret i32 10
positive:
  ret i32 20
}

; The test read as a value and as a condition across a shift, which clobbers the flags.
define i32 @add_eq_clobbered_i32(ptr %p, i32 %v) {
  %old = atomicrmw add ptr %p, i32 %v seq_cst
  %new = add i32 %old, %v
  %c = icmp eq i32 %new, 0
  %z = zext i1 %c to i32
  %amount = and i32 %v, 31
  %s = shl i32 %z, %amount
  %r = select i1 %c, i32 %s, i32 -1
  ret i32 %r
}

; The test read as a value and as a condition across a shift, which clobbers the flags.
define i32 @add_ne_clobbered_i32(ptr %p, i32 %v) {
  %old = atomicrmw add ptr %p, i32 %v seq_cst
  %new = add i32 %old, %v
  %c = icmp ne i32 %new, 0
  %z = zext i1 %c to i32
  %amount = and i32 %v, 31
  %s = shl i32 %z, %amount
  %r = select i1 %c, i32 %s, i32 -1
  ret i32 %r
}

; The test read as a value and as a condition across a shift, which clobbers the flags.
define i32 @add_slt_clobbered_i32(ptr %p, i32 %v) {
  %old = atomicrmw add ptr %p, i32 %v seq_cst
  %new = add i32 %old, %v
  %c = icmp slt i32 %new, 0
  %z = zext i1 %c to i32
  %amount = and i32 %v, 31
  %s = shl i32 %z, %amount
  %r = select i1 %c, i32 %s, i32 -1
  ret i32 %r
}

; The test read as a value and as a condition across a shift, which clobbers the flags.
define i32 @add_sgt_clobbered_i32(ptr %p, i32 %v) {
  %old = atomicrmw add ptr %p, i32 %v seq_cst
  %new = add i32 %old, %v
  %c = icmp sgt i32 %new, -1
  %z = zext i1 %c to i32
  %amount = and i32 %v, 31
  %s = shl i32 %z, %amount
  %r = select i1 %c, i32 %s, i32 -1
  ret i32 %r
}

; Two conditions on the sum need its value: lock xadd.
define i32 @add_two_conditions_i32(ptr %p, i32 %v) {
  %old = atomicrmw add ptr %p, i32 %v seq_cst
  %new = add i32 %old, %v
  %z = icmp eq i32 %new, 0
  %n = icmp slt i32 %new, 0
  %a = zext i1 %z to i32
  %b = zext i1 %n to i32
  %b2 = shl i32 %b, 1
  %r = or i32 %a, %b2
  ret i32 %r
}

; The sum read besides its test: lock xadd.
define i32 @sub_value_read_i32(ptr %p, i32 %v) {
  %old = atomicrmw sub ptr %p, i32 %v seq_cst
  %new = sub i32 %old, %v
  %z = icmp eq i32 %new, 0
  %r = select i1 %z, i32 -1, i32 %new
  ret i32 %r
}

; and has no condition on its old value: the loop.
define i1 @and_old_ne_i32(ptr %p, i32 %v) {
  %old = atomicrmw and ptr %p, i32 %v seq_cst
  %c = icmp ne i32 %old, %v
  ret i1 %c
}
