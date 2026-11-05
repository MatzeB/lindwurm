; Two recursive N-queens searches whose loops call themselves on a rare path.
;
; @first places one queen per column and stops at the first solution. Its
; column, the next column and the queen's slot are read only on the path
; through the call, which clobbers the registers the loop keeps them in:
; they are restored after the call, not on every round at the back edge
; (regalloc/regalloc.py, _header_keeps()). The loop's flag is true on three
; of the edges into its latch; the second and third `movl $1` are the first
; one still in its register (x86/late_combine.py, _previous_constant()).
;
; @all counts every solution. Its loop carries three pointers and a counter
; across the call, more values than there are callee-saved registers left
; free, so its entry turns out a value needed only after the loop rather
; than take a register another loop value arrives in (_takes_pending_home()).
;
; queens_search_check.ll runs both; queens_search_asm.mi has the assembly.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@size = dso_local global i32 8, align 4
@solutions = dso_local global i64 0, align 8
@row = dso_local global [8 x i32] zeroinitializer, align 16
@fore = dso_local global [16 x i32] zeroinitializer, align 16
@back = dso_local global [16 x i32] zeroinitializer, align 16
@placed = dso_local global [8 x i32] zeroinitializer, align 16

; Rows, rising and falling diagonals hold 1 while free. The falling diagonal
; of row r in column c is r - c + 7.
define void @first(i32 %col, ptr %done, ptr %rows, ptr %up, ptr %down, ptr %pos) {
entry:
  %c = sext i32 %col to i64
  %slot = getelementptr inbounds i32, ptr %pos, i64 %c
  %next = add nsw i32 %col, 1
  %last = icmp eq i32 %col, 7
  br i1 %last, label %base, label %loop

loop:
  %r = phi i64 [ 0, %entry ], [ %r.next, %latch ]
  store i32 0, ptr %done, align 4
  %row.p = getelementptr inbounds i32, ptr %rows, i64 %r
  %row.free = load i32, ptr %row.p, align 4
  %row.taken = icmp eq i32 %row.free, 0
  br i1 %row.taken, label %latch, label %rising

rising:
  %u = add nsw i64 %r, %c
  %up.p = getelementptr inbounds i32, ptr %up, i64 %u
  %up.free = load i32, ptr %up.p, align 4
  %up.taken = icmp eq i32 %up.free, 0
  br i1 %up.taken, label %latch, label %falling

falling:
  %d0 = sub nsw i64 %r, %c
  %d = add nsw i64 %d0, 7
  %down.p = getelementptr inbounds i32, ptr %down, i64 %d
  %down.free = load i32, ptr %down.p, align 4
  %down.taken = icmp eq i32 %down.free, 0
  br i1 %down.taken, label %latch, label %recurse

recurse:
  %r32 = trunc nuw nsw i64 %r to i32
  store i32 %r32, ptr %slot, align 4
  store i32 0, ptr %row.p, align 4
  store i32 0, ptr %up.p, align 4
  store i32 0, ptr %down.p, align 4
  tail call void @first(i32 %next, ptr %done, ptr %rows, ptr %up, ptr %down, ptr %pos)
  %stop.flag = load i32, ptr %done, align 4
  %stop = icmp ne i32 %stop.flag, 0
  br i1 %stop, label %exit, label %undo

undo:
  store i32 1, ptr %row.p, align 4
  store i32 1, ptr %up.p, align 4
  store i32 1, ptr %down.p, align 4
  %again.flag = load i32, ptr %done, align 4
  %again = icmp eq i32 %again.flag, 0
  br label %latch

latch:
  %go = phi i1 [ %again, %undo ], [ true, %loop ], [ true, %rising ], [ true, %falling ]
  %r.next = add nuw nsw i64 %r, 1
  %more = icmp ne i64 %r.next, 8
  %cont = and i1 %more, %go
  br i1 %cont, label %loop, label %exit

; The last column: the first free row, if any, completes the placement.
base:
  %b = phi i64 [ 0, %entry ], [ %b.next, %base.next ]
  %b.row.p = getelementptr inbounds i32, ptr %rows, i64 %b
  %b.row = load i32, ptr %b.row.p, align 4
  %b.u = add nsw i64 %b, 7
  %b.up.p = getelementptr inbounds i32, ptr %up, i64 %b.u
  %b.up = load i32, ptr %b.up.p, align 4
  %b.down.p = getelementptr inbounds i32, ptr %down, i64 %b
  %b.down = load i32, ptr %b.down.p, align 4
  %b.and0 = and i32 %b.row, %b.up
  %b.and = and i32 %b.and0, %b.down
  %b.free = icmp ne i32 %b.and, 0
  br i1 %b.free, label %found, label %base.next

base.next:
  %b.next = add nuw nsw i64 %b, 1
  %b.more = icmp ne i64 %b.next, 8
  br i1 %b.more, label %base, label %none

found:
  %b32 = trunc nuw nsw i64 %b to i32
  store i32 %b32, ptr %slot, align 4
  store i32 1, ptr %done, align 4
  br label %exit

none:
  store i32 0, ptr %done, align 4
  br label %exit

exit:
  ret void
}

; @row, @fore and @back hold the column a queen there was placed in, or 100
; while free: an entry below `col` is taken. The rising diagonal of row i in
; column c is c + i, the falling one size + c - i - 1.
define void @all(i32 %col) {
entry:
  %n = load i32, ptr @size, align 4
  %solved = icmp eq i32 %col, %n
  br i1 %solved, label %count, label %search

count:
  %s = load i64, ptr @solutions, align 8
  %s.next = add i64 %s, 1
  store i64 %s.next, ptr @solutions, align 8
  br label %exit

search:
  %any = icmp sgt i32 %n, 0
  br i1 %any, label %preheader, label %exit

preheader:
  %b0 = add nsw i32 %n, %col
  %b0.x = sext i32 %b0 to i64
  %back.p0 = getelementptr i32, ptr @back, i64 %b0.x
  %c = sext i32 %col to i64
  %fore.p0 = getelementptr inbounds i32, ptr @fore, i64 %c
  %placed.p = getelementptr inbounds i32, ptr @placed, i64 %c
  %next = add nsw i32 %col, 1
  br label %loop

loop:
  %limit = phi i32 [ %n, %preheader ], [ %limit.next, %latch ]
  %back.p = phi ptr [ %back.p0, %preheader ], [ %back.q, %latch ]
  %fore.p = phi ptr [ %fore.p0, %preheader ], [ %fore.q, %latch ]
  %row.p = phi ptr [ @row, %preheader ], [ %row.q, %latch ]
  %i = phi i32 [ 0, %preheader ], [ %i.next, %latch ]
  %back.q = getelementptr i8, ptr %back.p, i64 -4
  %row.at = load i32, ptr %row.p, align 4
  %row.taken = icmp slt i32 %row.at, %col
  br i1 %row.taken, label %latch, label %fore.test

fore.test:
  %fore.at = load i32, ptr %fore.p, align 4
  %fore.taken = icmp slt i32 %fore.at, %col
  br i1 %fore.taken, label %latch, label %back.test

back.test:
  %back.at = load i32, ptr %back.q, align 4
  %back.taken = icmp slt i32 %back.at, %col
  br i1 %back.taken, label %latch, label %place

place:
  store i32 %i, ptr %placed.p, align 4
  store i32 %col, ptr %back.q, align 4
  store i32 %col, ptr %fore.p, align 4
  store i32 %col, ptr %row.p, align 4
  tail call void @all(i32 %next)
  store i32 100, ptr %back.q, align 4
  store i32 100, ptr %fore.p, align 4
  store i32 100, ptr %row.p, align 4
  %limit.again = load i32, ptr @size, align 4
  br label %latch

latch:
  %limit.next = phi i32 [ %limit, %loop ], [ %limit, %fore.test ], [ %limit, %back.test ], [ %limit.again, %place ]
  %i.next = add nuw nsw i32 %i, 1
  %row.q = getelementptr inbounds i8, ptr %row.p, i64 4
  %fore.q = getelementptr inbounds i8, ptr %fore.p, i64 4
  %more = icmp slt i32 %i.next, %limit.next
  br i1 %more, label %loop, label %exit

exit:
  ret void
}
