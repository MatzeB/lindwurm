; The low bits of ordinary loads can be read at their own width. Atomic,
; volatile, full-width users and arithmetic with wrap flags keep the access.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

define i32 @code16(ptr %p) {
  %v = load i32, ptr %p, align 4
  %m = and i32 %v, 65535
  ret i32 %m
}

define i1 @code_eq(ptr %p) {
  %v = load i32, ptr %p, align 4
  %m = and i32 65535, %v
  %c = icmp eq i32 %m, 61
  ret i1 %c
}

define i1 @code_signed(ptr %p) {
  %v = load i32, ptr %p, align 1
  %m = and i32 %v, 65535
  %c = icmp sgt i32 %m, 32768
  ret i1 %c
}

define i1 @code_swapped(ptr %p) {
  %v = load i32, ptr %p, align 4
  %m = and i32 %v, 255
  %c = icmp sle i32 128, %m
  ret i1 %c
}

define i1 @code_out_of_range(ptr %p) {
  %v = load i32, ptr %p, align 4
  %m = and i32 %v, 65535
  %c = icmp eq i32 %m, 65536
  ret i1 %c
}

define i32 @code8_sparse(ptr %p) {
  %v = load i32, ptr %p, align 4
  %m = and i32 %v, 127
  ret i32 %m
}

define i32 @low32(ptr %p) {
  %v = load i64, ptr %p, align 8
  %m = trunc i64 %v to i32
  ret i32 %m
}

define i32 @two_masks(ptr %p) {
  %v = load i32, ptr %p, align 4
  %a = and i32 %v, 65535
  %b = and i32 %v, 255
  %r = add i32 %a, %b
  ret i32 %r
}

define i32 @wide_user(ptr %p, ptr %out) {
  %v = load i32, ptr %p, align 4
  store i32 %v, ptr %out, align 4
  %m = and i32 %v, 65535
  ret i32 %m
}

define i32 @volatile_code(ptr %p) {
  %v = load volatile i32, ptr %p, align 4
  %m = and i32 %v, 65535
  ret i32 %m
}

define i32 @atomic_code(ptr %p) {
  %v = load atomic i32, ptr %p monotonic, align 4
  %m = and i32 %v, 65535
  ret i32 %m
}

define i32 @wrap_flags(ptr %p) {
  %v = load i32, ptr %p, align 4
  %a = add nsw i32 %v, 2147483647
  %m = and i32 %a, 65535
  ret i32 %m
}

define i32 @before_store(ptr %p) {
  %v = load i32, ptr %p, align 4
  store i32 0, ptr %p, align 4
  %m = and i32 %v, 65535
  ret i32 %m
}

define i32 @masked_and_truncated(ptr %p) {
  %v = load i32, ptr %p, align 4
  %a = and i32 %v, 65535
  %b = trunc i32 %v to i8
  %s = sext i8 %b to i32
  %r = add i32 %a, %s
  ret i32 %r
}

; The signed truncation is defined for negative values fitting in i16.
; Restoring the load's width with zext must drop that truncation's nsw flag.
define i32 @signed_truncation(ptr %p) {
  %v = load i32, ptr %p, align 4
  %t = trunc nsw i32 %v to i16
  %z = zext i16 %t to i32
  %m = and i32 %v, 65535
  %r = add i32 %z, %m
  ret i32 %r
}
