; On the second visit %current is zero and %previous is one. The PHIs
; take their inputs together, regardless of their order in the block.
define i64 @binary() #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ 1, %loop ]
  %current = phi i64 [ 1, %entry ], [ 0, %loop ]
  %previous = phi i64 [ 0, %entry ], [ %current, %loop ]
  %first = icmp eq i64 %i, 0
  br i1 %first, label %loop, label %exit
exit:
  %r = or i64 %previous, %current
  ret i64 %r
}

define i1 @compare() #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ 1, %loop ]
  %current = phi i64 [ 1, %entry ], [ 0, %loop ]
  %previous = phi i64 [ 0, %entry ], [ %current, %loop ]
  %first = icmp eq i64 %i, 0
  br i1 %first, label %loop, label %exit
exit:
  %r = icmp ule i64 %previous, %current
  ret i1 %r
}

; The first visit never uses %previous. Ignoring the poison input still
; requires the other incoming value to dominate the PHI.
define i64 @common() #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ 1, %loop ]
  %current = phi i64 [ 1, %entry ], [ 0, %loop ]
  %previous = phi i64 [ poison, %entry ], [ %current, %loop ]
  %first = icmp eq i64 %i, 0
  br i1 %first, label %loop, label %exit
exit:
  ret i64 %previous
}

attributes #0 = { "target-cpu"="haswell" "tune-cpu"="znver4" }
