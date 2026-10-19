target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i64 @unsigned_pair(i64 %a, i64 %b) {
  %q = udiv i64 %a, %b
  %r = urem i64 %a, %b
  %v = xor i64 %q, %r
  ret i64 %v
}

define i64 @signed_pair(i64 %a, i64 %b) {
  %r = srem i64 %a, %b
  %q = sdiv i64 %a, %b
  %v = xor i64 %q, %r
  ret i64 %v
}

define i32 @unsigned_pair32(i32 %a, i32 %b) {
  %q = udiv i32 %a, %b
  %r = urem i32 %a, %b
  %v = xor i32 %q, %r
  ret i32 %v
}

define i5 @signed_pair5(i5 %a, i5 %b) {
  %q = sdiv i5 %a, %b
  %r = srem i5 %a, %b
  %v = xor i5 %q, %r
  ret i5 %v
}

define i24 @unsigned_pair24(i24 %a, i24 %b) {
  %r = urem i24 %a, %b
  %q = udiv i24 %a, %b
  %v = xor i24 %q, %r
  ret i24 %v
}

define i64 @safe_pair(i64 %a, i64 %b) {
  %divisor = or i64 %b, 1
  %q = udiv i64 %a, %divisor
  %r = urem i64 %a, %divisor
  %v = xor i64 %q, %r
  ret i64 %v
}

define i64 @load_pair(i64 %a, ptr %p) {
  %b = load i64, ptr %p
  %q = udiv i64 %a, %b
  %r = urem i64 %a, %b
  %v = xor i64 %q, %r
  ret i64 %v
}

define i64 @store_barrier(i64 %a, i64 %b, ptr %p) {
  %q = udiv i64 %a, %b
  store volatile i64 %q, ptr %p
  %r = urem i64 %a, %b
  %v = xor i64 %q, %r
  ret i64 %v
}

define i64 @mixed_signs(i64 %a, i64 %b) {
  %q = udiv i64 %a, %b
  %r = srem i64 %a, %b
  %v = xor i64 %q, %r
  ret i64 %v
}

define i64 @different_operands(i64 %a, i64 %b, i64 %c) {
  %q = udiv i64 %a, %b
  %r = urem i64 %a, %c
  %v = xor i64 %q, %r
  ret i64 %v
}

define i64 @different_blocks(i64 %a, i64 %b, i1 %condition) {
  %q = udiv i64 %a, %b
  br i1 %condition, label %remainder, label %exit
remainder:
  %r = urem i64 %a, %b
  %v = xor i64 %q, %r
  ret i64 %v
exit:
  ret i64 %q
}
