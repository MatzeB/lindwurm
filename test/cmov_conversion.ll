; Selects for cmov conversion (x86/cmov_conversion.py). The sifting loops
; choose between cheap indices on a comparison of loaded values: a branch
; does not wait for the loads, so these become branches. The maximum is
; carried from one iteration to the next through the cmov itself and stays.

; Follow the larger child down an implicit binary tree in %a, moving it up,
; until a child would be at %n or beyond. Returns where the walk ended.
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
  %left.p = getelementptr double, ptr %a, i64 %left
  %right.p = getelementptr double, ptr %a, i64 %right
  %left.v = load double, ptr %left.p
  %right.v = load double, ptr %right.p
  %less = fcmp olt double %left.v, %right.v
  %next = select i1 %less, i64 %right, i64 %left
  %next.p = getelementptr double, ptr %a, i64 %next
  %next.v = load double, ptr %next.p
  %i.p = getelementptr double, ptr %a, i64 %i
  store double %next.v, ptr %i.p
  %next.twice = shl i64 %next, 1
  %next.right = add i64 %next.twice, 2
  %more = icmp slt i64 %next.right, %n
  br i1 %more, label %loop, label %done

done:
  %end = phi i64 [ %start, %entry ], [ %next, %loop ]
  ret i64 %end
}

; As @sift on integer keys, but the smaller child also moves, to where the
; larger one was: one comparison selects both ways round, and once more.
; All three cmovs read the same flags and convert together.
define i64 @sift_pair(ptr %a, i64 %n, i64 %start) {
entry:
  %first = shl i64 %start, 1
  %first.right = add i64 %first, 2
  %enter = icmp slt i64 %first.right, %n
  br i1 %enter, label %loop, label %done

loop:
  %i = phi i64 [ %start, %entry ], [ %next, %loop ]
  %sum = phi i64 [ 0, %entry ], [ %sum.next, %loop ]
  %twice = shl i64 %i, 1
  %left = add i64 %twice, 1
  %right = add i64 %twice, 2
  %left.p = getelementptr i64, ptr %a, i64 %left
  %right.p = getelementptr i64, ptr %a, i64 %right
  %left.v = load i64, ptr %left.p
  %right.v = load i64, ptr %right.p
  %less = icmp slt i64 %left.v, %right.v
  %next = select i1 %less, i64 %right, i64 %left
  %other = select i1 %less, i64 %left, i64 %right
  %again = select i1 %less, i64 %twice, i64 %i
  ; A select only loaded from would keep the group a cmov (a tree search
  ; would mispredict): %other is also summed.
  %mix = xor i64 %again, %other
  %sum.next = add i64 %sum, %mix
  %next.p = getelementptr i64, ptr %a, i64 %next
  %next.v = load i64, ptr %next.p
  %other.p = getelementptr i64, ptr %a, i64 %other
  %other.v = load i64, ptr %other.p
  %i.p = getelementptr i64, ptr %a, i64 %i
  store i64 %next.v, ptr %i.p
  store i64 %other.v, ptr %next.p
  %next.twice = shl i64 %next, 1
  %next.right = add i64 %next.twice, 2
  %more = icmp slt i64 %next.right, %n
  br i1 %more, label %loop, label %done

done:
  %end = phi i64 [ %start, %entry ], [ %next, %loop ]
  %total = phi i64 [ 0, %entry ], [ %sum.next, %loop ]
  %result = add i64 %end, %total
  ret i64 %result
}

; The running maximum depends on the previous one through the cmov: a
; branch would gain nothing on that chain.
define i64 @maximum(ptr %p, i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %max = phi i64 [ 0, %entry ], [ %max.next, %loop ]
  %p.i = getelementptr i64, ptr %p, i64 %i
  %v = load i64, ptr %p.i
  %greater = icmp sgt i64 %v, %max
  %max.next = select i1 %greater, i64 %v, i64 %max
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %done

done:
  ret i64 %max.next
}

; Outside of a loop, nothing is converted.
define i64 @larger_child(ptr %a, i64 %i) {
  %twice = shl i64 %i, 1
  %left = add i64 %twice, 1
  %right = add i64 %twice, 2
  %left.p = getelementptr double, ptr %a, i64 %left
  %right.p = getelementptr double, ptr %a, i64 %right
  %left.v = load double, ptr %left.p
  %right.v = load double, ptr %right.p
  %less = fcmp olt double %left.v, %right.v
  %next = select i1 %less, i64 %right, i64 %left
  ret i64 %next
}
