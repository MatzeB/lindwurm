; Cmov conversion converts only in loops whose critical path carries over
; from one iteration to the next (x86/cmov_conversion.py,
; doc/x86_cmov_conversion.md, "Profitability").

; Each iteration loads a slot and the state it points to, as PAQ8's
; ContextMap::mix1 does per context, and stores one of two cheap updates of
; the slot depending on a hash of the state, which comes a load later. Nothing that the comparison waits for
; reaches the next iteration: the gain of a branch is the same in the first
; and the second iteration (LLVM converts it, its gain taking an eighth of
; the depth), and the processor overlaps the iterations anyway. The select
; stays a CMOV.
define void @update_slots(ptr %slots, ptr %states, ptr %out, i64 %n) {
entry:
  %enter = icmp sgt i64 %n, 0
  br i1 %enter, label %loop, label %done

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %slot.p = getelementptr i64, ptr %slots, i64 %i
  %slot = load i64, ptr %slot.p
  %state.p = getelementptr i32, ptr %states, i64 %slot
  %state = load i32, ptr %state.p
  %hash = mul i32 %state, -1640531535
  %low = lshr i32 %hash, 22
  %full = icmp eq i32 %low, 1023
  %reset = or i64 %slot, 1023
  %bumped = add i64 %slot, 1
  %update = select i1 %full, i64 %reset, i64 %bumped
  %mixed = mul i64 %update, 40503
  %mixed.again = mul i64 %mixed, 40503
  %out.p = getelementptr i64, ptr %out, i64 %i
  store i64 %mixed.again, ptr %out.p
  %i.next = add nuw nsw i64 %i, 1
  %more = icmp slt i64 %i.next, %n
  br i1 %more, label %loop, label %done

done:
  ret void
}

; A sift step chooses the next index from a comparison of loaded children:
; the next iteration's loads wait for it, so the critical path carries over
; and its gain grows with every iteration. The select becomes a branch.
define i64 @sift(ptr %a, i64 %n, i64 %start) {
entry:
  %first = shl i64 %start, 1
  %first.right = add i64 %first, 2
  %enter = icmp slt i64 %first.right, %n
  br i1 %enter, label %loop, label %done

loop:
  %i = phi i64 [ %start, %entry ], [ %next, %loop ]
  %twice = shl i64 %i, 1
  %left = add i64 %twice, 1
  %right = add i64 %twice, 2
  %left.p = getelementptr i64, ptr %a, i64 %left
  %right.p = getelementptr i64, ptr %a, i64 %right
  %left.v = load i64, ptr %left.p
  %right.v = load i64, ptr %right.p
  %less = icmp slt i64 %left.v, %right.v
  %next = select i1 %less, i64 %right, i64 %left
  %next.p = getelementptr i64, ptr %a, i64 %next
  %next.v = load i64, ptr %next.p
  %i.p = getelementptr i64, ptr %a, i64 %i
  store i64 %next.v, ptr %i.p
  %next.twice = shl i64 %next, 1
  %next.right = add i64 %next.twice, 2
  %more = icmp slt i64 %next.right, %n
  br i1 %more, label %loop, label %done

done:
  %end = phi i64 [ %start, %entry ], [ %next, %loop ]
  ret i64 %end
}
