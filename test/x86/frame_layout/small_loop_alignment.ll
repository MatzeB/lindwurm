; Innermost loops of a few instructions are aligned to 32 bytes, so that
; they never straddle a 64-byte line; longer ones keep 16 (doc/block_layout.md,
; "Loop alignment"). @scan is yacr2's column scan in Maze3: six
; instructions, 17 bytes.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; The first nonzero byte of a column with stride %stride, from row %i to %n.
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

; A loop of more than eight instructions keeps 16-byte alignment.
define i32 @mix(ptr %p, i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %h = phi i32 [ 17, %entry ], [ %h4, %loop ]
  %q = getelementptr inbounds i32, ptr %p, i64 %i
  %v = load i32, ptr %q, align 4
  %h1 = xor i32 %h, %v
  %h2 = mul i32 %h1, 16777619
  %s = lshr i32 %h2, 13
  %h3 = xor i32 %h2, %s
  %r = shl i32 %h3, 5
  %h4 = add i32 %h3, %r
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %exit

exit:
  ret i32 %h4
}
