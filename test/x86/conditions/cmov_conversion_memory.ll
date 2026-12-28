; Cmov conversion counts a value a loop carries through memory: a store of
; one iteration that the next iteration's load reads back
; (x86/cmov_memory_carry.py, doc/x86_cmov_conversion.md, "Carried through
; memory").

; A row of a dynamic program: each cell is the larger of the cell before it
; plus a transition and an input, clamped from below, and stored where the
; next iteration loads it as the cell before. The critical path runs from
; one iteration to the next through the store and the load, so the loop
; carries it and both selects become branches.
define void @carry(ptr %row, ptr %tr, ptr %in, i64 %n) {
entry:
  br label %loop

loop:
  %k = phi i64 [ 1, %entry ], [ %k.next, %loop ]
  %k.prev = add nsw i64 %k, -1
  %prev.p = getelementptr inbounds i32, ptr %row, i64 %k.prev
  %prev = load i32, ptr %prev.p
  %t.p = getelementptr inbounds i32, ptr %tr, i64 %k.prev
  %t = load i32, ptr %t.p
  %sum = add nsw i32 %prev, %t
  %in.p = getelementptr inbounds i32, ptr %in, i64 %k
  %v = load i32, ptr %in.p
  %more.v = icmp sgt i32 %v, %sum
  %best = select i1 %more.v, i32 %v, i32 %sum
  %u.p = getelementptr inbounds i32, ptr %tr, i64 %k
  %u = load i32, ptr %u.p
  %next = add nsw i32 %best, %u
  %low = icmp slt i32 %next, -987654321
  %clamped = select i1 %low, i32 -987654321, i32 %next
  %row.p = getelementptr inbounds i32, ptr %row, i64 %k
  store i32 %clamped, ptr %row.p
  %k.next = add nuw nsw i64 %k, 1
  %again = icmp slt i64 %k.next, %n
  br i1 %again, label %loop, label %done

done:
  ret void
}

; The next iteration reads only two bytes of the stored four: no carry is
; counted, nothing carries the critical path, and the selects stay CMOVs.
define void @narrower_load(ptr %row, ptr %tr, ptr %in, i64 %n) {
entry:
  br label %loop

loop:
  %k = phi i64 [ 1, %entry ], [ %k.next, %loop ]
  %k.prev = add nsw i64 %k, -1
  %prev.p = getelementptr inbounds i32, ptr %row, i64 %k.prev
  %prev.h = load i16, ptr %prev.p
  %prev = sext i16 %prev.h to i32
  %t.p = getelementptr inbounds i32, ptr %tr, i64 %k.prev
  %t = load i32, ptr %t.p
  %sum = add nsw i32 %prev, %t
  %in.p = getelementptr inbounds i32, ptr %in, i64 %k
  %v = load i32, ptr %in.p
  %more.v = icmp sgt i32 %v, %sum
  %best = select i1 %more.v, i32 %v, i32 %sum
  %u.p = getelementptr inbounds i32, ptr %tr, i64 %k
  %u = load i32, ptr %u.p
  %next = add nsw i32 %best, %u
  %low = icmp slt i32 %next, -987654321
  %clamped = select i1 %low, i32 -987654321, i32 %next
  %row.p = getelementptr inbounds i32, ptr %row, i64 %k
  store i32 %clamped, ptr %row.p
  %k.next = add nuw nsw i64 %k, 1
  %again = icmp slt i64 %k.next, %n
  br i1 %again, label %loop, label %done

done:
  ret void
}

; The load reads what the store wrote two iterations before, which is not
; modelled: the selects stay.
define void @distance_two(ptr %row, ptr %tr, ptr %in, i64 %n) {
entry:
  br label %loop

loop:
  %k = phi i64 [ 1, %entry ], [ %k.next, %loop ]
  %k.prev = add nsw i64 %k, -1
  %k.prev2 = add nsw i64 %k, -2
  %prev.p = getelementptr inbounds i32, ptr %row, i64 %k.prev2
  %prev = load i32, ptr %prev.p
  %t.p = getelementptr inbounds i32, ptr %tr, i64 %k.prev
  %t = load i32, ptr %t.p
  %sum = add nsw i32 %prev, %t
  %in.p = getelementptr inbounds i32, ptr %in, i64 %k
  %v = load i32, ptr %in.p
  %more.v = icmp sgt i32 %v, %sum
  %best = select i1 %more.v, i32 %v, i32 %sum
  %u.p = getelementptr inbounds i32, ptr %tr, i64 %k
  %u = load i32, ptr %u.p
  %next = add nsw i32 %best, %u
  %low = icmp slt i32 %next, -987654321
  %clamped = select i1 %low, i32 -987654321, i32 %next
  %row.p = getelementptr inbounds i32, ptr %row, i64 %k
  store i32 %clamped, ptr %row.p
  %k.next = add nuw nsw i64 %k, 1
  %again = icmp slt i64 %k.next, %n
  br i1 %again, label %loop, label %done

done:
  ret void
}

; A call in the loop may write the cell: no carry, the selects stay.
declare void @g()

define void @call(ptr %row, ptr %tr, ptr %in, i64 %n) {
entry:
  br label %loop

loop:
  %k = phi i64 [ 1, %entry ], [ %k.next, %loop ]
  %k.prev = add nsw i64 %k, -1
  %prev.p = getelementptr inbounds i32, ptr %row, i64 %k.prev
  %prev = load i32, ptr %prev.p
  %t.p = getelementptr inbounds i32, ptr %tr, i64 %k.prev
  %t = load i32, ptr %t.p
  %sum = add nsw i32 %prev, %t
  %in.p = getelementptr inbounds i32, ptr %in, i64 %k
  %v = load i32, ptr %in.p
  %more.v = icmp sgt i32 %v, %sum
  %best = select i1 %more.v, i32 %v, i32 %sum
  %u.p = getelementptr inbounds i32, ptr %tr, i64 %k
  %u = load i32, ptr %u.p
  %next = add nsw i32 %best, %u
  %low = icmp slt i32 %next, -987654321
  %clamped = select i1 %low, i32 -987654321, i32 %next
  %row.p = getelementptr inbounds i32, ptr %row, i64 %k
  store i32 %clamped, ptr %row.p
  call void @g()
  %k.next = add nuw nsw i64 %k, 1
  %again = icmp slt i64 %k.next, %n
  br i1 %again, label %loop, label %done

done:
  ret void
}

; The store does not run on every iteration: no carry, the selects stay.
define void @conditional_store(ptr %row, ptr %tr, ptr %in, i64 %n) {
entry:
  br label %loop

loop:
  %k = phi i64 [ 1, %entry ], [ %k.next, %latch ]
  %k.prev = add nsw i64 %k, -1
  %prev.p = getelementptr inbounds i32, ptr %row, i64 %k.prev
  %prev = load i32, ptr %prev.p
  %t.p = getelementptr inbounds i32, ptr %tr, i64 %k.prev
  %t = load i32, ptr %t.p
  %sum = add nsw i32 %prev, %t
  %in.p = getelementptr inbounds i32, ptr %in, i64 %k
  %v = load i32, ptr %in.p
  %more.v = icmp sgt i32 %v, %sum
  %best = select i1 %more.v, i32 %v, i32 %sum
  %u.p = getelementptr inbounds i32, ptr %tr, i64 %k
  %u = load i32, ptr %u.p
  %next = add nsw i32 %best, %u
  %low = icmp slt i32 %next, -987654321
  %clamped = select i1 %low, i32 -987654321, i32 %next
  %keep = icmp eq i32 %u, 0
  br i1 %keep, label %latch, label %write

write:
  %row.p = getelementptr inbounds i32, ptr %row, i64 %k
  store i32 %clamped, ptr %row.p
  br label %latch

latch:
  %k.next = add nuw nsw i64 %k, 1
  %again = icmp slt i64 %k.next, %n
  br i1 %again, label %loop, label %done

done:
  ret void
}

; The cell is overwritten after the load in the same iteration, so the next
; iteration's load does not read the stored value: no carry, the selects
; stay.
define void @overwritten(ptr %row, ptr %tr, ptr %in, i64 %n) {
entry:
  br label %loop

loop:
  %k = phi i64 [ 1, %entry ], [ %k.next, %loop ]
  %k.prev = add nsw i64 %k, -1
  %prev.p = getelementptr inbounds i32, ptr %row, i64 %k.prev
  %prev = load i32, ptr %prev.p
  %t.p = getelementptr inbounds i32, ptr %tr, i64 %k.prev
  %t = load i32, ptr %t.p
  %sum = add nsw i32 %prev, %t
  %in.p = getelementptr inbounds i32, ptr %in, i64 %k
  %v = load i32, ptr %in.p
  %more.v = icmp sgt i32 %v, %sum
  %best = select i1 %more.v, i32 %v, i32 %sum
  %u.p = getelementptr inbounds i32, ptr %tr, i64 %k
  %u = load i32, ptr %u.p
  %next = add nsw i32 %best, %u
  %low = icmp slt i32 %next, -987654321
  %clamped = select i1 %low, i32 -987654321, i32 %next
  %row.p = getelementptr inbounds i32, ptr %row, i64 %k
  store i32 %clamped, ptr %row.p
  store i32 0, ptr %prev.p
  %k.next = add nuw nsw i64 %k, 1
  %again = icmp slt i64 %k.next, %n
  br i1 %again, label %loop, label %done

done:
  ret void
}

; The base pointer steps instead of an index: the stored cell is still the
; next iteration's cell before, and both selects become branches.
define void @stepped_base(ptr %row, ptr %tr, ptr %in, ptr %end) {
entry:
  %first = getelementptr inbounds i8, ptr %row, i64 4
  br label %loop

loop:
  %p = phi ptr [ %first, %entry ], [ %p.next, %loop ]
  %q = phi ptr [ %tr, %entry ], [ %q.next, %loop ]
  %prev.p = getelementptr inbounds i8, ptr %p, i64 -4
  %prev = load i32, ptr %prev.p
  %t = load i32, ptr %q
  %sum = add nsw i32 %prev, %t
  %v = load i32, ptr %in
  %more.v = icmp sgt i32 %v, %sum
  %best = select i1 %more.v, i32 %v, i32 %sum
  %u.p = getelementptr inbounds i8, ptr %q, i64 4
  %u = load i32, ptr %u.p
  %next = add nsw i32 %best, %u
  %low = icmp slt i32 %next, -987654321
  %clamped = select i1 %low, i32 -987654321, i32 %next
  store i32 %clamped, ptr %p
  %p.next = getelementptr inbounds i8, ptr %p, i64 4
  %q.next = getelementptr inbounds i8, ptr %q, i64 4
  %again = icmp ult ptr %p.next, %end
  br i1 %again, label %loop, label %done

done:
  ret void
}

; The cell is stored twice; the next iteration reads the second store, the
; clamped value, which carries the critical path: both selects become
; branches.
define void @stored_twice(ptr %row, ptr %tr, ptr %in, i64 %n) {
entry:
  br label %loop

loop:
  %k = phi i64 [ 1, %entry ], [ %k.next, %loop ]
  %k.prev = add nsw i64 %k, -1
  %prev.p = getelementptr inbounds i32, ptr %row, i64 %k.prev
  %prev = load i32, ptr %prev.p
  %t.p = getelementptr inbounds i32, ptr %tr, i64 %k.prev
  %t = load i32, ptr %t.p
  %sum = add nsw i32 %prev, %t
  %in.p = getelementptr inbounds i32, ptr %in, i64 %k
  %v = load i32, ptr %in.p
  %more.v = icmp sgt i32 %v, %sum
  %best = select i1 %more.v, i32 %v, i32 %sum
  %row.p = getelementptr inbounds i32, ptr %row, i64 %k
  store i32 %best, ptr %row.p
  %u.p = getelementptr inbounds i32, ptr %tr, i64 %k
  %u = load i32, ptr %u.p
  %next = add nsw i32 %best, %u
  %low = icmp slt i32 %next, -987654321
  %clamped = select i1 %low, i32 -987654321, i32 %next
  store i32 %clamped, ptr %row.p
  %k.next = add nuw nsw i64 %k, 1
  %again = icmp slt i64 %k.next, %n
  br i1 %again, label %loop, label %done

done:
  ret void
}

; A second index is reset on the back edge, to zero here and to an
; immediate, an undefined value or a global's address below: its back-edge
; value has no step, nor operands to read one from. Its accesses pair with
; nothing, and the carry of the row is counted as in @carry.
define void @reset_zero(ptr %row, ptr %tr, ptr %in, i64 %n) {
entry:
  br label %loop

loop:
  %k = phi i64 [ 1, %entry ], [ %k.next, %loop ]
  %z = phi i64 [ %n, %entry ], [ 0, %loop ]
  %k.prev = add nsw i64 %k, -1
  %prev.p = getelementptr inbounds i32, ptr %row, i64 %k.prev
  %prev = load i32, ptr %prev.p
  %t.p = getelementptr inbounds i32, ptr %tr, i64 %k.prev
  %t = load i32, ptr %t.p
  %sum = add nsw i32 %prev, %t
  %in.p = getelementptr inbounds i32, ptr %in, i64 %k
  %v = load i32, ptr %in.p
  %more.v = icmp sgt i32 %v, %sum
  %best = select i1 %more.v, i32 %v, i32 %sum
  %u.p = getelementptr inbounds i32, ptr %tr, i64 %k
  %u = load i32, ptr %u.p
  %next = add nsw i32 %best, %u
  %low = icmp slt i32 %next, -987654321
  %clamped = select i1 %low, i32 -987654321, i32 %next
  %z.p = getelementptr i32, ptr %in, i64 %z
  %z.v = load i32, ptr %z.p
  %z.w = add i32 %z.v, %clamped
  %z.q = getelementptr i8, ptr %z.p, i64 4
  store i32 %z.w, ptr %z.q
  %row.p = getelementptr inbounds i32, ptr %row, i64 %k
  store i32 %clamped, ptr %row.p
  %k.next = add nuw nsw i64 %k, 1
  %again = icmp slt i64 %k.next, %n
  br i1 %again, label %loop, label %done

done:
  ret void
}

define void @reset_immediate(ptr %row, ptr %tr, ptr %in, i64 %n) {
entry:
  br label %loop

loop:
  %k = phi i64 [ 1, %entry ], [ %k.next, %loop ]
  %z = phi i64 [ %n, %entry ], [ 9999999999, %loop ]
  %k.prev = add nsw i64 %k, -1
  %prev.p = getelementptr inbounds i32, ptr %row, i64 %k.prev
  %prev = load i32, ptr %prev.p
  %t.p = getelementptr inbounds i32, ptr %tr, i64 %k.prev
  %t = load i32, ptr %t.p
  %sum = add nsw i32 %prev, %t
  %in.p = getelementptr inbounds i32, ptr %in, i64 %k
  %v = load i32, ptr %in.p
  %more.v = icmp sgt i32 %v, %sum
  %best = select i1 %more.v, i32 %v, i32 %sum
  %u.p = getelementptr inbounds i32, ptr %tr, i64 %k
  %u = load i32, ptr %u.p
  %next = add nsw i32 %best, %u
  %low = icmp slt i32 %next, -987654321
  %clamped = select i1 %low, i32 -987654321, i32 %next
  %z.p = getelementptr i32, ptr %in, i64 %z
  %z.v = load i32, ptr %z.p
  %z.w = add i32 %z.v, %clamped
  %z.q = getelementptr i8, ptr %z.p, i64 4
  store i32 %z.w, ptr %z.q
  %row.p = getelementptr inbounds i32, ptr %row, i64 %k
  store i32 %clamped, ptr %row.p
  %k.next = add nuw nsw i64 %k, 1
  %again = icmp slt i64 %k.next, %n
  br i1 %again, label %loop, label %done

done:
  ret void
}

define void @reset_undef(ptr %row, ptr %tr, ptr %in, i64 %n) {
entry:
  br label %loop

loop:
  %k = phi i64 [ 1, %entry ], [ %k.next, %loop ]
  %z = phi i64 [ %n, %entry ], [ undef, %loop ]
  %k.prev = add nsw i64 %k, -1
  %prev.p = getelementptr inbounds i32, ptr %row, i64 %k.prev
  %prev = load i32, ptr %prev.p
  %t.p = getelementptr inbounds i32, ptr %tr, i64 %k.prev
  %t = load i32, ptr %t.p
  %sum = add nsw i32 %prev, %t
  %in.p = getelementptr inbounds i32, ptr %in, i64 %k
  %v = load i32, ptr %in.p
  %more.v = icmp sgt i32 %v, %sum
  %best = select i1 %more.v, i32 %v, i32 %sum
  %u.p = getelementptr inbounds i32, ptr %tr, i64 %k
  %u = load i32, ptr %u.p
  %next = add nsw i32 %best, %u
  %low = icmp slt i32 %next, -987654321
  %clamped = select i1 %low, i32 -987654321, i32 %next
  %z.p = getelementptr i32, ptr %in, i64 %z
  %z.v = load i32, ptr %z.p
  %z.w = add i32 %z.v, %clamped
  %z.q = getelementptr i8, ptr %z.p, i64 4
  store i32 %z.w, ptr %z.q
  %row.p = getelementptr inbounds i32, ptr %row, i64 %k
  store i32 %clamped, ptr %row.p
  %k.next = add nuw nsw i64 %k, 1
  %again = icmp slt i64 %k.next, %n
  br i1 %again, label %loop, label %done

done:
  ret void
}

@cells = global [64 x i32] zeroinitializer

define void @reset_symbol(ptr %row, ptr %tr, ptr %in, i64 %n) {
entry:
  br label %loop

loop:
  %k = phi i64 [ 1, %entry ], [ %k.next, %loop ]
  %zb = phi ptr [ %in, %entry ], [ @cells, %loop ]
  %k.prev = add nsw i64 %k, -1
  %prev.p = getelementptr inbounds i32, ptr %row, i64 %k.prev
  %prev = load i32, ptr %prev.p
  %t.p = getelementptr inbounds i32, ptr %tr, i64 %k.prev
  %t = load i32, ptr %t.p
  %sum = add nsw i32 %prev, %t
  %in.p = getelementptr inbounds i32, ptr %in, i64 %k
  %v = load i32, ptr %in.p
  %more.v = icmp sgt i32 %v, %sum
  %best = select i1 %more.v, i32 %v, i32 %sum
  %u.p = getelementptr inbounds i32, ptr %tr, i64 %k
  %u = load i32, ptr %u.p
  %next = add nsw i32 %best, %u
  %low = icmp slt i32 %next, -987654321
  %clamped = select i1 %low, i32 -987654321, i32 %next
  %z.p = getelementptr i32, ptr %zb, i64 %k
  %z.v = load i32, ptr %z.p
  %z.w = add i32 %z.v, %clamped
  %z.q = getelementptr i8, ptr %z.p, i64 4
  store i32 %z.w, ptr %z.q
  %row.p = getelementptr inbounds i32, ptr %row, i64 %k
  store i32 %clamped, ptr %row.p
  %k.next = add nuw nsw i64 %k, 1
  %again = icmp slt i64 %k.next, %n
  br i1 %again, label %loop, label %done

done:
  ret void
}
