; Hot innermost loops are kept within as few 64-byte lines as their bytes
; need (doc/block_layout.md, "Line runs"): block layout marks them, and
; emission puts `.p2align 6,,K` with K = (S - 1) % 64 for an estimated S
; bytes in front, which pads only where the loop would cross one more line.
; @hash, 16-byte aligned, gets it; @scan fits its 32-byte alignment; @calls
; leaves the line at its call; @inner falls into a loop that runs about
; one and a half rounds, where the padding would cost more than it saves.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i32 @hash(ptr %p, i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %h = phi i32 [ 17, %entry ], [ %h6, %loop ]
  %q = getelementptr inbounds i32, ptr %p, i64 %i
  %v = load i32, ptr %q, align 4
  %h1 = xor i32 %h, %v
  %h2 = mul i32 %h1, 16777619
  %s = lshr i32 %h2, 13
  %h3 = xor i32 %h2, %s
  %r = shl i32 %h3, 5
  %h4 = add i32 %h3, %r
  %t = lshr i32 %h4, 7
  %h5 = xor i32 %h4, %t
  %h6 = mul i32 %h5, 668265261
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %exit

exit:
  ret i32 %h6
}

define i64 @scan(ptr %p, i64 %stride, i64 %i, i64 %n) {
entry:
  br label %loop

loop:
  %row = phi i64 [ %i, %entry ], [ %row.next, %next ]
  %offset = mul i64 %row, %stride
  %q = getelementptr inbounds i8, ptr %p, i64 %offset
  %c = load i8, ptr %q, align 1
  %zero = icmp eq i8 %c, 0
  br i1 %zero, label %next, label %exit

next:
  %row.next = add i64 %row, 1
  %more = icmp ule i64 %row.next, %n
  br i1 %more, label %loop, label %exit

exit:
  %r = phi i64 [ %row, %loop ], [ %row.next, %next ]
  ret i64 %r
}

declare void @visit(i64)

define void @calls(i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  call void @visit(i64 %i)
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %exit

exit:
  ret void
}

define i64 @inner(ptr %p, i64 %n) {
entry:
  br label %outer

outer:
  %j = phi i64 [ 0, %entry ], [ %j.next, %outer.latch ]
  %acc = phi i64 [ 0, %entry ], [ %sum, %outer.latch ]
  %row = getelementptr inbounds [4 x i64], ptr %p, i64 %j
  br label %loop

loop:
  %k = phi i64 [ 0, %outer ], [ %k.next, %loop ]
  %a = phi i64 [ %acc, %outer ], [ %sum, %loop ]
  %q = getelementptr inbounds i64, ptr %row, i64 %k
  %v = load i64, ptr %q, align 8
  %w = mul i64 %v, %v
  %x = xor i64 %w, %a
  %sum = add i64 %x, %v
  %k.next = add i64 %k, 1
  %more = icmp ult i64 %k.next, 4
  br i1 %more, label %loop, label %outer.latch, !prof !0

outer.latch:
  %j.next = add i64 %j, 1
  %again = icmp ult i64 %j.next, %n
  br i1 %again, label %outer, label %exit, !prof !1

exit:
  ret i64 %sum
}

!0 = !{!"branch_weights", i32 1, i32 2}
!1 = !{!"branch_weights", i32 100, i32 1}
