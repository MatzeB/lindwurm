target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Sibling calls of each kind, with their callees, compared with llc's
; (sibling_calls_check.ll).

define i32 @g(i32 %x) noinline {
  %m = mul i32 %x, 3
  %r = add i32 %m, 1
  ret i32 %r
}

define i32 @h(i32 %a, i32 %b) noinline {
  %d = shl i32 %b, 1
  %r = sub i32 %a, %d
  ret i32 %r
}

define i32 @sum8(i32 %a, i32 %b, i32 %c, i32 %d, i32 %e, i32 %f, i32 %g, i32 %h) noinline {
  %1 = mul i32 %b, 2
  %2 = mul i32 %c, 3
  %3 = mul i32 %d, 5
  %4 = mul i32 %e, 7
  %5 = mul i32 %f, 11
  %6 = mul i32 %g, 13
  %7 = mul i32 %h, 17
  %s1 = add i32 %a, %1
  %s2 = add i32 %s1, %2
  %s3 = add i32 %s2, %3
  %s4 = add i32 %s3, %4
  %s5 = add i32 %s4, %5
  %s6 = add i32 %s5, %6
  %s7 = add i32 %s6, %7
  ret i32 %s7
}

define i1 @odd(i32 %x) noinline {
  %r = trunc i32 %x to i1
  ret i1 %r
}

define i32 @only(i32 %x) {
  %r = tail call i32 @g(i32 %x)
  ret i32 %r
}

define i32 @after(i32 %x) {
  %a = call i32 @g(i32 %x)
  %r = tail call i32 @h(i32 %a, i32 %x)
  ret i32 %r
}

define i32 @indirect(ptr %f, i32 %x) {
  %r = tail call i32 %f(i32 %x)
  ret i32 %r
}

define i32 @either(i32 %c, i32 %x) {
  %t = icmp slt i32 %c, 0
  br i1 %t, label %a, label %b
a:
  %r1 = tail call i32 @g(i32 %x)
  br label %j
b:
  %r2 = tail call i32 @h(i32 %x, i32 %c)
  br label %j
j:
  %r = phi i32 [ %r1, %a ], [ %r2, %b ]
  ret i32 %r
}

; Eight arguments, all in registers, in another order.
define i32 @eight(i32 %a, i32 %b, i32 %c, i32 %d, i32 %e, i32 %f, i32 %g, i32 %h) {
  %r = tail call i32 @sum8(i32 %h, i32 %g, i32 %f, i32 %e, i32 %d, i32 %c, i32 %b, i32 %a)
  ret i32 %r
}

define i1 @forward_bool(i32 %x) {
  %r = tail call i1 @odd(i32 %x)
  ret i1 %r
}

; The guard is checked before the jump.
define i32 @protected(i32 %x) sspreq {
  %r = tail call i32 @g(i32 %x)
  ret i32 %r
}
