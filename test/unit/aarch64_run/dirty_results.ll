target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Results callees declare zeroext or signext, which AAPCS64 lets them leave
; with anything above bit 31 (dirty_results_check.ll has such callees),
; forwarded where a whole X register is read, compared with llc's.

declare zeroext i8 @zero_char(i32)
declare zeroext i16 @zero_short(i32)
declare signext i8 @sign_char(i32)
declare zeroext i1 @zero_bool(i32)

define i64 @joined(i1 %c, i16 %o) noinline {
entry:
  br i1 %c, label %a, label %b
a:
  %r = call zeroext i8 @zero_char(i32 1)
  %w = zext i8 %r to i16
  br label %e
b:
  %k = lshr i16 %o, 9
  br label %e
e:
  %p = phi i16 [ %w, %a ], [ %k, %b ]
  %x = zext i16 %p to i64
  ret i64 %x
}

define i64 @frozen(i32 %i) noinline {
  %r = call zeroext i16 @zero_short(i32 %i)
  %f = freeze i16 %r
  %x = zext i16 %f to i64
  ret i64 %x
}

define i64 @stored_word(i32 %i, ptr %p) noinline {
  %r = call zeroext i8 @zero_char(i32 %i)
  %w = zext i8 %r to i32
  store i32 %w, ptr %p
  %y = zext i32 %w to i64
  ret i64 %y
}

define i64 @selected(i32 %i, i1 %c, i8 zeroext %o) noinline {
  %r = call zeroext i8 @zero_char(i32 %i)
  %s = select i1 %c, i8 %r, i8 %o
  %x = zext i8 %s to i64
  ret i64 %x
}

define i64 @masked(i32 %i) noinline {
  %r = call zeroext i8 @zero_char(i32 %i)
  %w = zext i8 %r to i32
  %a = and i32 %w, 255
  %x = zext i32 %a to i64
  ret i64 %x
}

define i64 @indexed(i32 %i, ptr %p) noinline {
  %r = call zeroext i8 @zero_char(i32 %i)
  %x = zext i8 %r to i64
  %g = getelementptr i8, ptr %p, i64 %x
  %v = load i8, ptr %g
  %z = zext i8 %v to i64
  ret i64 %z
}

define i64 @signed_twice(i32 %i) noinline {
  %r = call signext i8 @sign_char(i32 %i)
  %w = sext i8 %r to i32
  %x = sext i32 %w to i64
  ret i64 %x
}

define i64 @signed_then_zero(i32 %i) noinline {
  %r = call signext i8 @sign_char(i32 %i)
  %w = sext i8 %r to i32
  %x = zext i32 %w to i64
  ret i64 %x
}

define i64 @negated_bool(i32 %i) noinline {
  %r = call zeroext i1 @zero_bool(i32 %i)
  %x = zext i1 %r to i64
  %y = sub i64 0, %x
  ret i64 %y
}

define i64 @looped(i32 %n) noinline {
entry:
  br label %l
l:
  %i = phi i32 [ 0, %entry ], [ %j, %l ]
  %q = phi i8 [ 0, %entry ], [ %r, %l ]
  %s = phi i64 [ 0, %entry ], [ %t, %l ]
  %x = zext i8 %q to i64
  %t = add i64 %s, %x
  %r = call zeroext i8 @zero_char(i32 %i)
  %j = add i32 %i, 1
  %c = icmp eq i32 %j, %n
  br i1 %c, label %e, label %l
e:
  ret i64 %t
}
