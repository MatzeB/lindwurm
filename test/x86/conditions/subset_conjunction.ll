; A subset test `(x & m) == x` joined with a zero test: the zero word is
; `x & ~m`, one `andn` with BMI (folding a load of x), not `(x & m) ^ x`.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i32 @subset_and_zero(i64 %x, i64 %m, i64 %y, i64 %n, i32 %a, i32 %b) #0 {
  %masked = and i64 %x, %m
  %subset = icmp eq i64 %masked, %x
  %clear = and i64 %y, %n
  %zero = icmp eq i64 %clear, 0
  %both = select i1 %subset, i1 %zero, i1 false
  %r = select i1 %both, i32 %a, i32 %b
  ret i32 %r
}

define i32 @subset_of_load(ptr %p, i64 %m, i64 %y, i64 %n, i32 %a, i32 %b) #0 {
  %x = load i64, ptr %p, align 8
  %masked = and i64 %m, %x
  %subset = icmp eq i64 %x, %masked
  %clear = and i64 %y, %n
  %zero = icmp eq i64 %clear, 0
  %both = and i1 %zero, %subset
  %r = select i1 %both, i32 %a, i32 %b
  ret i32 %r
}

define i32 @subset_without_bmi(i64 %x, i64 %m, i64 %y, i64 %n, i32 %a, i32 %b) {
  %masked = and i64 %x, %m
  %subset = icmp eq i64 %masked, %x
  %clear = and i64 %y, %n
  %zero = icmp eq i64 %clear, 0
  %both = select i1 %subset, i1 %zero, i1 false
  %r = select i1 %both, i32 %a, i32 %b
  ret i32 %r
}

; The AND stays for its store and x is a constant: the XOR is one
; instruction, `andn` would need 3 in a register.
define i32 @shared_constant_subset(i32 %c, i32 %y, ptr %p, i32 %a, i32 %b) #0 {
  %low = and i32 %c, 3
  store i32 %low, ptr %p, align 4
  %all = icmp eq i32 %low, 3
  %zero = icmp eq i32 %y, 0
  %both = and i1 %all, %zero
  %r = select i1 %both, i32 %a, i32 %b
  ret i32 %r
}

attributes #0 = { "target-features"="+bmi" }
