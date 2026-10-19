target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i128 @wide_add(i128 %a, i128 %b) {
  %r = add i128 %a, %b
  ret i128 %r
}

define i128 @wide_sub(i128 %a, i128 %b) {
  %r = sub i128 %a, %b
  ret i128 %r
}

define i128 @wide_mul(i128 %a, i128 %b) {
  %r = mul i128 %a, %b
  ret i128 %r
}

define i128 @wide_shl(i128 %a, i128 %b) {
  %r = shl i128 %a, %b
  ret i128 %r
}

define i128 @wide_lshr(i128 %a, i128 %b) {
  %r = lshr i128 %a, %b
  ret i128 %r
}

define i128 @wide_ashr(i128 %a, i128 %b) {
  %r = ashr i128 %a, %b
  ret i128 %r
}

define i128 @wide_and(i128 %a, i128 %b) {
  %r = and i128 %a, %b
  ret i128 %r
}

define i128 @wide_or(i128 %a, i128 %b) {
  %r = or i128 %a, %b
  ret i128 %r
}

define i128 @wide_xor(i128 %a, i128 %b) {
  %r = xor i128 %a, %b
  ret i128 %r
}

define i1 @wide_eq(i128 %a, i128 %b) {
  %r = icmp eq i128 %a, %b
  ret i1 %r
}

define i1 @wide_ne(i128 %a, i128 %b) {
  %r = icmp ne i128 %a, %b
  ret i1 %r
}

define i1 @wide_slt(i128 %a, i128 %b) {
  %r = icmp slt i128 %a, %b
  ret i1 %r
}

define i1 @wide_sle(i128 %a, i128 %b) {
  %r = icmp sle i128 %a, %b
  ret i1 %r
}

define i1 @wide_sgt(i128 %a, i128 %b) {
  %r = icmp sgt i128 %a, %b
  ret i1 %r
}

define i1 @wide_sge(i128 %a, i128 %b) {
  %r = icmp sge i128 %a, %b
  ret i1 %r
}

define i1 @wide_ult(i128 %a, i128 %b) {
  %r = icmp ult i128 %a, %b
  ret i1 %r
}

define i1 @wide_ule(i128 %a, i128 %b) {
  %r = icmp ule i128 %a, %b
  ret i1 %r
}

define i1 @wide_ugt(i128 %a, i128 %b) {
  %r = icmp ugt i128 %a, %b
  ret i1 %r
}

define i1 @wide_uge(i128 %a, i128 %b) {
  %r = icmp uge i128 %a, %b
  ret i1 %r
}

define i128 @wide_load(ptr %p) {
  %v = load i128, ptr %p, align 1
  ret i128 %v
}

define void @wide_store(ptr %p, i128 %v) {
  store i128 %v, ptr %p, align 1
  ret void
}

define i128 @wide_select(i1 %c, i128 %a, i128 %b) {
  %r = select i1 %c, i128 %a, i128 %b
  ret i128 %r
}

define i128 @wide_stack(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i128 %v, i64 %last) {
  %hi = zext i64 %last to i128
  %s = shl i128 %hi, 64
  %r = xor i128 %v, %s
  ret i128 %r
}

define i128 @wide_stack_gap(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i128 %v) {
  %lo = zext i64 %g to i128
  %r = add i128 %v, %lo
  ret i128 %r
}

define i128 @wide_sext(i8 %v) {
  %r = sext i8 %v to i128
  ret i128 %r
}

define i64 @wide_trunc(i128 %v) {
  %r = trunc i128 %v to i64
  ret i64 %r
}

define i128 @wide_loop(i128 %v, i32 %n) {
entry:
  br label %loop
loop:
  %value = phi i128 [ %v, %entry ], [ %next, %loop ]
  %i = phi i32 [ %n, %entry ], [ %dec, %loop ]
  %next = add i128 %value, 18446744073709551617
  %dec = sub i32 %i, 1
  %more = icmp ne i32 %dec, 0
  br i1 %more, label %loop, label %exit
exit:
  ret i128 %next
}

define i128 @wide_indirect(ptr %fn, i128 %a, i128 %b) {
  %r = call i128 %fn(i128 %a, i128 %b)
  ret i128 %r
}

define i128 @wide_relay(i128 %v, i64 %last) {
  %r = call i128 @wide_stack(i64 1, i64 2, i64 3, i64 4, i64 5, i128 %v, i64 %last)
  %s = call i128 @wide_add(i128 %r, i128 18446744073709551617)
  ret i128 %s
}

define i128 @wide_stack_relay(i128 %v) {
  %r = call i128 @wide_stack_gap(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i128 %v)
  ret i128 %r
}

define i128 @wide_volatile(ptr %dst, ptr %src) {
  %v = load volatile i128, ptr %src, align 16
  store volatile i128 %v, ptr %dst, align 16
  ret i128 %v
}

define i128 @wide_freeze(i128 %v) {
  %r = freeze i128 %v
  ret i128 %r
}

define ptr @wide_gep(ptr %base, i128 %index) {
  %r = getelementptr i8, ptr %base, i128 %index
  ret ptr %r
}
