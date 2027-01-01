target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; (x & m) == m and != m: BICS of m and x, also with x shifted; a narrow
; compare and an AND with another reader keep AND and CMP.

define i64 @eq_i32(i64 %a, i64 %b) {
  %x = trunc i64 %a to i32
  %m = trunc i64 %b to i32
  %and = and i32 %x, %m
  %c = icmp eq i32 %and, %m
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @ne_swapped_i32(i64 %a, i64 %b) {
  %x = trunc i64 %a to i32
  %m = trunc i64 %b to i32
  %and = and i32 %m, %x
  %c = icmp ne i32 %m, %and
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @shifted_i32(i64 %a, i64 %b) {
  %x = trunc i64 %a to i32
  %m = trunc i64 %b to i32
  %s = shl i32 %x, 3
  %and = and i32 %s, %m
  %c = icmp eq i32 %and, %m
  %r = select i1 %c, i64 %a, i64 %b
  ret i64 %r
}

define i64 @eq_i64(i64 %a, i64 %b) {
  %x = freeze i64 %a
  %m = freeze i64 %b
  %and = and i64 %x, %m
  %c = icmp eq i64 %and, %m
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @ne_swapped_i64(i64 %a, i64 %b) {
  %x = freeze i64 %a
  %m = freeze i64 %b
  %and = and i64 %m, %x
  %c = icmp ne i64 %m, %and
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @shifted_i64(i64 %a, i64 %b) {
  %x = freeze i64 %a
  %m = freeze i64 %b
  %s = shl i64 %x, 3
  %and = and i64 %s, %m
  %c = icmp eq i64 %and, %m
  %r = select i1 %c, i64 %a, i64 %b
  ret i64 %r
}

define i64 @branch_bit(i64 %a, i64 %b) {
entry:
  %n = and i64 %b, 63
  %m = shl i64 1, %n
  %and = and i64 %m, %a
  %c = icmp eq i64 %and, %m
  br i1 %c, label %t, label %f
t:
  ret i64 11
f:
  ret i64 5
}

define i64 @narrow_i16(i64 %a, i64 %b) {
  %x = trunc i64 %a to i16
  %m = trunc i64 %b to i16
  %and = and i16 %x, %m
  %c = icmp eq i16 %and, %m
  %r = zext i1 %c to i64
  ret i64 %r
}

define i64 @shared_and(i64 %a, i64 %b) {
  %and = and i64 %a, %b
  %c = icmp eq i64 %and, %b
  %r = select i1 %c, i64 %and, i64 7
  ret i64 %r
}
