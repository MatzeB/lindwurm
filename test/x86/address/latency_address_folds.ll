; A table decoder in the shape of zlib's inflate_fast: the entry pointer
; `here` feeds two loads of its block and block arguments on both edges, so
; it must be in a register; the length load feeds the bit buffer the loop
; carries and the type load the branch.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Both loads take `table + 4 * index` as their address; the LEA remains for
; the block arguments.
define i64 @decode(ptr %table, ptr %in, i64 %n, ptr %out) {
entry:
  br label %loop

loop:
  %hold = phi i64 [ 0, %entry ], [ %next, %latch ]
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]
  %index = and i64 %hold, 511
  %here = getelementptr inbounds [4 x i8], ptr %table, i64 %index
  %bits.p = getelementptr inbounds i8, ptr %here, i64 1
  %bits = load i8, ptr %bits.p, align 1
  %bits.64 = zext i8 %bits to i64
  %shifted = lshr i64 %hold, %bits.64
  %op = load i8, ptr %here, align 2
  %literal = icmp eq i8 %op, 0
  br i1 %literal, label %emit, label %other

emit:
  %entry.emit = phi ptr [ %here, %loop ]
  %value.p = getelementptr inbounds i8, ptr %entry.emit, i64 2
  %value = load i16, ptr %value.p, align 2
  %slot = getelementptr inbounds i16, ptr %out, i64 %i
  store i16 %value, ptr %slot, align 2
  br label %latch

other:
  %entry.other = phi ptr [ %here, %loop ]
  %extra.p = getelementptr inbounds i8, ptr %entry.other, i64 2
  %extra = load i16, ptr %extra.p, align 2
  %extra.64 = zext i16 %extra to i64
  %slot.other = getelementptr inbounds i64, ptr %out, i64 %extra.64
  store i64 %i, ptr %slot.other, align 8
  br label %latch

latch:
  %in.p = getelementptr inbounds i8, ptr %in, i64 %i
  %byte = load i8, ptr %in.p, align 1
  %byte.64 = zext i8 %byte to i64
  %byte.shifted = shl i64 %byte.64, 56
  %next = or i64 %shifted, %byte.shifted
  %i.next = add nuw i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i64 %next
}

; The same loop where the lookup block is reached only through a rare edge:
; the loads read through the LEA, as before.
define i64 @decode_cold(ptr %table, ptr %in, i64 %n, ptr %out) {
entry:
  br label %loop

loop:
  %hold = phi i64 [ 0, %entry ], [ %next, %latch ]
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]
  %rare = icmp eq i64 %hold, 12345
  br i1 %rare, label %lookup, label %latch.direct, !prof !0

lookup:
  %index = and i64 %hold, 511
  %here = getelementptr inbounds [4 x i8], ptr %table, i64 %index
  %bits.p = getelementptr inbounds i8, ptr %here, i64 1
  %bits = load i8, ptr %bits.p, align 1
  %bits.64 = zext i8 %bits to i64
  %shifted = lshr i64 %hold, %bits.64
  %op = load i8, ptr %here, align 2
  %literal = icmp eq i8 %op, 0
  br i1 %literal, label %emit, label %other

emit:
  %entry.emit = phi ptr [ %here, %lookup ]
  %value.p = getelementptr inbounds i8, ptr %entry.emit, i64 2
  %value = load i16, ptr %value.p, align 2
  %slot = getelementptr inbounds i16, ptr %out, i64 %i
  store i16 %value, ptr %slot, align 2
  br label %latch

other:
  %entry.other = phi ptr [ %here, %lookup ]
  store ptr %entry.other, ptr %out, align 8
  br label %latch

latch.direct:
  br label %latch

latch:
  %kept = phi i64 [ %shifted, %emit ], [ %shifted, %other ], [ %hold, %latch.direct ]
  %in.p = getelementptr inbounds i8, ptr %in, i64 %i
  %byte = load i8, ptr %in.p, align 1
  %byte.64 = zext i8 %byte to i64
  %next = add i64 %kept, %byte.64
  %i.next = add nuw i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i64 %next
}

; The loaded byte is only stored: nothing waits for it, so the load reads
; through the LEA.
define void @copy_entries(ptr %table, ptr %in, i64 %n, ptr %out, ptr %log) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]
  %in.p = getelementptr inbounds i8, ptr %in, i64 %i
  %byte = load i8, ptr %in.p, align 1
  %index = zext i8 %byte to i64
  %here = getelementptr inbounds [4 x i8], ptr %table, i64 %index
  %op = load i8, ptr %here, align 2
  %slot = getelementptr inbounds i8, ptr %out, i64 %i
  store i8 %op, ptr %slot, align 1
  %odd = trunc i64 %i to i1
  br i1 %odd, label %left, label %right

left:
  %entry.left = phi ptr [ %here, %loop ]
  store ptr %entry.left, ptr %log, align 8
  br label %latch

right:
  %entry.right = phi ptr [ %here, %loop ]
  %log.right = getelementptr inbounds i8, ptr %log, i64 8
  store ptr %entry.right, ptr %log.right, align 8
  br label %latch

latch:
  %i.next = add nuw i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

; Optimizing for size keeps the shorter accesses through the LEA.
define i64 @decode_optsize(ptr %table, ptr %in, i64 %n, ptr %out) optsize {
entry:
  br label %loop

loop:
  %hold = phi i64 [ 0, %entry ], [ %next, %latch ]
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]
  %index = and i64 %hold, 511
  %here = getelementptr inbounds [4 x i8], ptr %table, i64 %index
  %bits.p = getelementptr inbounds i8, ptr %here, i64 1
  %bits = load i8, ptr %bits.p, align 1
  %bits.64 = zext i8 %bits to i64
  %shifted = lshr i64 %hold, %bits.64
  %op = load i8, ptr %here, align 2
  %literal = icmp eq i8 %op, 0
  br i1 %literal, label %emit, label %other

emit:
  %entry.emit = phi ptr [ %here, %loop ]
  store ptr %entry.emit, ptr %out, align 8
  br label %latch

other:
  %entry.other = phi ptr [ %here, %loop ]
  %log = getelementptr inbounds i8, ptr %out, i64 8
  store ptr %entry.other, ptr %log, align 8
  br label %latch

latch:
  %in.p = getelementptr inbounds i8, ptr %in, i64 %i
  %byte = load i8, ptr %in.p, align 1
  %byte.64 = zext i8 %byte to i64
  %next = add i64 %shifted, %byte.64
  %i.next = add nuw i64 %i, 1
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret i64 %next
}

!0 = !{!"branch_weights", i32 1, i32 1000}
