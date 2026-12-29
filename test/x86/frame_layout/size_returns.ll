; Return copies (doc/tail_duplication.md, "Limits"): @speed copies its
; return into each path, and so do the epilogues of its frame; @size,
; compiled for size, jumps to one return from every path. @size_bare, also
; compiled for size, has no frame: its return is a lone ret, shorter than a
; jump, and each path that layout leaves jumping to it takes a copy.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @g(i64)

define i64 @speed(i64 %n) {
entry:
  %c = call i64 @g(i64 %n)
  %neg = icmp slt i64 %c, 0
  br i1 %neg, label %ret, label %second

second:
  %d = call i64 @g(i64 %c)
  %zero = icmp eq i64 %d, 0
  br i1 %zero, label %ret, label %third

third:
  %e = call i64 @g(i64 %d)
  %sum = add i64 %e, %n
  br label %ret

ret:
  %r = phi i64 [ -1, %entry ], [ %c, %second ], [ %sum, %third ]
  ret i64 %r
}

define i64 @size(i64 %n) optsize {
entry:
  %c = call i64 @g(i64 %n)
  %neg = icmp slt i64 %c, 0
  br i1 %neg, label %ret, label %second

second:
  %d = call i64 @g(i64 %c)
  %zero = icmp eq i64 %d, 0
  br i1 %zero, label %ret, label %third

third:
  %e = call i64 @g(i64 %d)
  %sum = add i64 %e, %n
  br label %ret

ret:
  %r = phi i64 [ -1, %entry ], [ %c, %second ], [ %sum, %third ]
  ret i64 %r
}

define i32 @size_bare(i32 %x, i32 %y, ptr %p) optsize {
entry:
  %big = icmp sgt i32 %x, 100
  br i1 %big, label %product, label %small

product:
  %m = mul i32 %y, %x
  store i32 %m, ptr %p
  br label %ret

small:
  %over = icmp sgt i32 %y, 9
  br i1 %over, label %flip, label %quotient

flip:
  %f = xor i32 %y, 5
  store i32 %x, ptr %p
  br label %ret

quotient:
  %q = sdiv i32 %y, %x
  br label %ret

ret:
  %r = phi i32 [ %m, %product ], [ %f, %flip ], [ %q, %quotient ]
  ret i32 %r
}
