target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define i64 @narrow_pair(i32 %a, i32 %b, ptr %out) {
  %x = zext i32 %a to i64
  %y = zext i32 %b to i64
  %r = urem i64 %x, %y
  store i64 %r, ptr %out
  %q = udiv i64 %x, %y
  ret i64 %q
}

define i64 @guarded_pair(i64 %a, i32 %b, ptr %out) {
  %y = zext i32 %b to i64
  %r = urem i64 %a, %y
  store i64 %r, ptr %out
  %q = udiv i64 %a, %y
  ret i64 %q
}

define i64 @wide_divisor(i32 %a, i64 %b, ptr %out) {
  %x = zext i32 %a to i64
  %q = udiv i64 %x, %b
  %r = urem i64 %x, %b
  store i64 %r, ptr %out
  ret i64 %q
}

define i64 @guarded_wide(i64 %a, i64 %b, ptr %out) {
  %q = udiv i64 %a, %b
  %r = urem i64 %a, %b
  store i64 %r, ptr %out
  ret i64 %q
}

define i64 @guarded_signed(i64 %a, i64 %b, ptr %out) {
  %q = sdiv i64 %a, %b
  %r = srem i64 %a, %b
  store i64 %r, ptr %out
  ret i64 %q
}

; The SysV ABI initially puts the divisor in the width test's scratch register.
define i64 @guarded_divisor_in_rdx(i64 %a, ptr %out, i64 %b) {
  %q = udiv i64 %a, %b
  %r = urem i64 %a, %b
  store i64 %r, ptr %out
  ret i64 %q
}

define i64 @masked_pair(i64 %a, i64 %b, ptr %out) {
  %x = and i64 %a, 4294967295
  %y = and i64 %b, 255
  %q = udiv i64 %x, %y
  %r = urem i64 %x, %y
  store i64 %r, ptr %out
  ret i64 %q
}

define i64 @digit_loop(i64 %value, i8 %base, ptr %out) {
  %divisor = zext i8 %base to i64
  br label %loop
loop:
  %n = phi i64 [%value, %0], [%q, %loop]
  %p = phi ptr [%out, %0], [%next, %loop]
  %r = urem i64 %n, %divisor
  %digit = trunc i64 %r to i8
  store i8 %digit, ptr %p
  %next = getelementptr i8, ptr %p, i64 1
  %q = udiv i64 %n, %divisor
  %last = icmp eq i64 %q, 0
  br i1 %last, label %exit, label %loop
exit:
  %end = ptrtoint ptr %next to i64
  %start = ptrtoint ptr %out to i64
  %length = sub i64 %end, %start
  ret i64 %length
}
