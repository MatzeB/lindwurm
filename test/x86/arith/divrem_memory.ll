target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define i64 @memory_pair(i64 %a, i64 %b, ptr %p) {
  %r = urem i64 %a, %b
  %old = load i64, ptr %p
  %sum = add i64 %old, %r
  store i64 %sum, ptr %p
  %q = udiv i64 %a, %b
  %result = xor i64 %q, %r
  ret i64 %result
}

define i64 @memory_signed(i64 %a, i64 %b, ptr %p) {
  %q = sdiv i64 %a, %b
  store i64 %q, ptr %p
  %r = srem i64 %a, %b
  ret i64 %r
}

define i64 @changed_divisor(i64 %a, ptr %p) {
  %b = load i64, ptr %p
  %q = udiv i64 %a, %b
  store i64 3, ptr %p
  %c = load i64, ptr %p
  %r = urem i64 %a, %c
  %result = xor i64 %q, %r
  ret i64 %result
}
