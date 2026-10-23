; Extensions that read their loads from memory although the loaded value has
; other users, in other blocks, or a store follows the load, and extensions
; that CSE keeps once (isel/generic_rewrite.py, x86/isel, ir_transform/cse.py).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; The count is compared in the load's block and extended in the next one, as
; in gobmk's do_play_move: `movslq (mem)` serves both.
define void @extended_in_successor(ptr %list, i32 %value) {
entry:
  %count.address = getelementptr i8, ptr %list, i64 12
  %count = load i32, ptr %count.address, align 4
  %full = icmp sgt i32 %count, 19
  br i1 %full, label %exit, label %append

append:
  %index = sext i32 %count to i64
  %slot = getelementptr [20 x i32], ptr %list, i64 0, i64 %index
  store i32 %value, ptr %slot, align 4
  %next = add nsw i32 %count, 1
  store i32 %next, ptr %count.address, align 4
  br label %exit

exit:
  ret void
}

; Two blocks extend the same load, which is also stored narrow: one
; `movslq (mem)` for all three.
define void @extended_twice(ptr %p, ptr %table, ptr %out, i1 %c) {
entry:
  %v = load i32, ptr %p, align 4
  store i32 %v, ptr %out, align 4
  br i1 %c, label %left, label %right

left:
  %i = sext i32 %v to i64
  %a = getelementptr i32, ptr %table, i64 %i
  store i32 1, ptr %a, align 4
  ret void

right:
  %j = sext i32 %v to i64
  %b = getelementptr i32, ptr %table, i64 %j
  store i32 2, ptr %b, align 4
  ret void
}

; NPB's rank: the old count is an index, the incremented one goes back. The
; extension comes after the store in the block, and still reads the load.
define void @scatter(ptr %counts, ptr %keys, ptr %out, i64 %n) {
entry:
  br label %loop

loop:
  %k = phi i64 [ 0, %entry ], [ %k.next, %loop ]
  %key.address = getelementptr i32, ptr %keys, i64 %k
  %key = load i32, ptr %key.address, align 4
  %bucket = zext i32 %key to i64
  %count.address = getelementptr i32, ptr %counts, i64 %bucket
  %count = load i32, ptr %count.address, align 4
  %incremented = add nsw i32 %count, 1
  store i32 %incremented, ptr %count.address, align 4
  %position = sext i32 %count to i64
  %slot = getelementptr i32, ptr %out, i64 %position
  store i32 %key, ptr %slot, align 4
  %k.next = add nuw i64 %k, 1
  %done = icmp eq i64 %k.next, %n
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

; hmmer's DigitizeSequence: `ashr (shl x, 24), 24` extends the low byte's
; sign, `movsbl (mem)`; the low 16 bits of a register `movswq`.
define i32 @low_byte_sign(ptr %p) {
  %v = load i32, ptr %p, align 4
  %s = shl i32 %v, 24
  %r = ashr exact i32 %s, 24
  ret i32 %r
}

define i64 @low_half_sign(i64 %x) {
  %s = shl i64 %x, 48
  %r = ashr i64 %s, 48
  ret i64 %r
}

; gobmk's fastlib: the position is extended for the entry's square and again
; for two neighbours on separate conditional paths. The neighbours alone
; would not share one extension, which would then run on paths needing
; neither; CSE still lets the entry's serve both.
define i32 @position_in_branches(ptr %board, i32 %pos, i1 %c1, i1 %c2, i1 %c3) {
entry:
  %e.pos = add nsw i32 %pos, 1
  %e.index = sext i32 %e.pos to i64
  %e.address = getelementptr i8, ptr %board, i64 %e.index
  %e = load i8, ptr %e.address, align 1
  %e.empty = icmp eq i8 %e, 0
  %go = and i1 %e.empty, %c1
  br i1 %go, label %a, label %b

a:
  br i1 %c2, label %north, label %join

north:
  %n.pos = add nsw i32 %pos, 20
  %n.index = sext i32 %n.pos to i64
  %n.address = getelementptr i8, ptr %board, i64 %n.index
  %n = load i8, ptr %n.address, align 1
  %n.wide = zext i8 %n to i32
  br label %join

b:
  br i1 %c3, label %south, label %join

south:
  %s.pos = add nsw i32 %pos, -20
  %s.index = sext i32 %s.pos to i64
  %s.address = getelementptr i8, ptr %board, i64 %s.index
  %s = load i8, ptr %s.address, align 1
  %s.wide = zext i8 %s to i32
  br label %join

join:
  %v = phi i32 [ %n.wide, %north ], [ %s.wide, %south ], [ 0, %a ], [ 0, %b ]
  ret i32 %v
}
