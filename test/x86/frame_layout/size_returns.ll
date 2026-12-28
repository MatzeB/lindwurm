; Return copies (doc/tail_duplication.md, "Limits"): @speed copies its
; return into each path, and so do the epilogues of its frame; @size,
; compiled for size, jumps to one return from every path.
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
