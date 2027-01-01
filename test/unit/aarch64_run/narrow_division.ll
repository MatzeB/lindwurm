target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Narrow unsigned divisions, remainders and non-wrapping products, sums
; and shifts of zero-extended values stay zero-extended in their
; carriers; wrapping ones and a bound at the type's limit do not.

define i64 @divide_chain_i16(i64 %a, i64 %b) {
  %ab = trunc i64 %a to i8
  %bb = trunc i64 %b to i8
  %x = zext i8 %ab to i16
  %y = zext i8 %bb to i16
  %m1 = mul nuw i16 %x, 3
  %s1 = shl nuw i16 %y, 1
  %d1 = or i16 %s1, 1
  %q1 = udiv i16 %m1, %d1
  %m2 = add nuw i16 %y, 5
  %q2 = udiv i16 %q1, %m2
  %r1 = urem i16 %m1, %m2
  %sum = add i16 %q2, %r1
  %e = zext i16 %sum to i64
  ret i64 %e
}

define i64 @bound_at_limit_i16(i64 %a, i64 %b) {
  %ab = trunc i64 %a to i8
  %bb = trunc i64 %b to i8
  %x = zext i8 %ab to i16
  %y = zext i8 %bb to i16
  %full = mul nuw i16 %x, 257
  %d = or i16 %y, 1
  %q = udiv i16 %full, %d
  %e = zext i16 %q to i64
  %f = zext i16 %full to i64
  %g = add i64 %e, %f
  ret i64 %g
}

define i64 @wrapping_i16(i64 %a, i64 %b) {
  %ab = trunc i64 %a to i8
  %bb = trunc i64 %b to i8
  %x = zext i8 %ab to i16
  %y = zext i8 %bb to i16
  %m = mul i16 %x, %y
  %s = shl i16 %m, 3
  %a2 = add i16 %s, %x
  %d = or i16 %y, 1
  %q = udiv i16 %a2, %d
  %e = zext i16 %q to i64
  ret i64 %e
}

define i64 @signed_readers_i16(i64 %a, i64 %b) {
  %ab = trunc i64 %a to i8
  %bb = trunc i64 %b to i8
  %x = zext i8 %ab to i16
  %y = zext i8 %bb to i16
  %d = or i16 %y, 1
  %q = udiv i16 %x, %d
  %r = urem i16 %x, %d
  %qs = sext i16 %q to i64
  %rs = sext i16 %r to i64
  %c = icmp ult i16 %q, %r
  %cz = zext i1 %c to i64
  %t1 = add i64 %qs, %rs
  %t2 = add i64 %t1, %cz
  ret i64 %t2
}

define i64 @loop_quotient_i16(i64 %a, i64 %b) {
entry:
  %ab = trunc i64 %a to i8
  %bb = trunc i64 %b to i8
  %x = zext i8 %ab to i16
  %y = zext i8 %bb to i16
  %d = or i16 %y, 2
  br label %loop
loop:
  %v = phi i16 [ %x, %entry ], [ %q, %loop ]
  %n = phi i64 [ 0, %entry ], [ %n1, %loop ]
  %q = udiv i16 %v, %d
  %n1 = add i64 %n, 1
  %more = icmp ne i16 %q, 0
  br i1 %more, label %loop, label %exit
exit:
  %e = zext i16 %v to i64
  %r = add i64 %e, %n1
  ret i64 %r
}

define i64 @divide_chain_i8(i64 %a, i64 %b) {
  %ab = trunc i64 %a to i4
  %bb = trunc i64 %b to i4
  %x = zext i4 %ab to i8
  %y = zext i4 %bb to i8
  %m1 = mul nuw i8 %x, 3
  %s1 = shl nuw i8 %y, 1
  %d1 = or i8 %s1, 1
  %q1 = udiv i8 %m1, %d1
  %m2 = add nuw i8 %y, 5
  %q2 = udiv i8 %q1, %m2
  %r1 = urem i8 %m1, %m2
  %sum = add i8 %q2, %r1
  %e = zext i8 %sum to i64
  ret i64 %e
}

define i64 @bound_at_limit_i8(i64 %a, i64 %b) {
  %ab = trunc i64 %a to i4
  %bb = trunc i64 %b to i4
  %x = zext i4 %ab to i8
  %y = zext i4 %bb to i8
  %full = mul nuw i8 %x, 17
  %d = or i8 %y, 1
  %q = udiv i8 %full, %d
  %e = zext i8 %q to i64
  %f = zext i8 %full to i64
  %g = add i64 %e, %f
  ret i64 %g
}

define i64 @wrapping_i8(i64 %a, i64 %b) {
  %ab = trunc i64 %a to i4
  %bb = trunc i64 %b to i4
  %x = zext i4 %ab to i8
  %y = zext i4 %bb to i8
  %m = mul i8 %x, %y
  %s = shl i8 %m, 3
  %a2 = add i8 %s, %x
  %d = or i8 %y, 1
  %q = udiv i8 %a2, %d
  %e = zext i8 %q to i64
  ret i64 %e
}

define i64 @signed_readers_i8(i64 %a, i64 %b) {
  %ab = trunc i64 %a to i4
  %bb = trunc i64 %b to i4
  %x = zext i4 %ab to i8
  %y = zext i4 %bb to i8
  %d = or i8 %y, 1
  %q = udiv i8 %x, %d
  %r = urem i8 %x, %d
  %qs = sext i8 %q to i64
  %rs = sext i8 %r to i64
  %c = icmp ult i8 %q, %r
  %cz = zext i1 %c to i64
  %t1 = add i64 %qs, %rs
  %t2 = add i64 %t1, %cz
  ret i64 %t2
}

define i64 @loop_quotient_i8(i64 %a, i64 %b) {
entry:
  %ab = trunc i64 %a to i4
  %bb = trunc i64 %b to i4
  %x = zext i4 %ab to i8
  %y = zext i4 %bb to i8
  %d = or i8 %y, 2
  br label %loop
loop:
  %v = phi i8 [ %x, %entry ], [ %q, %loop ]
  %n = phi i64 [ 0, %entry ], [ %n1, %loop ]
  %q = udiv i8 %v, %d
  %n1 = add i64 %n, 1
  %more = icmp ne i8 %q, 0
  br i1 %more, label %loop, label %exit
exit:
  %e = zext i8 %v to i64
  %r = add i64 %e, %n1
  ret i64 %r
}
